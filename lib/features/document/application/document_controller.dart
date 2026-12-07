import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/errors/app_failure.dart';
import '../../../core/files/pdf_file_validator.dart';
import '../../../core/files/safe_file_writer.dart';
import '../../../core/history/undo_history.dart';
import '../../../core/pdf/models/page_overlay.dart';
import '../../../core/pdf/models/source_document.dart';
import '../../../core/pdf/pdf_engine.dart';
import '../../../core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import '../../home/application/recent_files_controller.dart';
import '../domain/edit_session.dart';
import 'export_plan_builder.dart';

final pdfFileValidatorProvider = Provider<PdfFileValidator>((ref) => const PdfFileValidator());

/// Uzun süren işlem türü (arayüzde ilerleme göstermek için).
enum DocumentBusy { saving, merging }

/// Düzenleyicinin durumu.
@immutable
class DocumentState {
  const DocumentState({this.session, this.canUndo = false, this.canRedo = false, this.isDirty = false, this.busy});

  /// `null` = açık belge yok (veya kaydetme sırasında yeniden yükleniyor).
  final EditSession? session;
  final bool canUndo;
  final bool canRedo;

  /// Kaydedilmemiş değişiklik var mı?
  final bool isDirty;
  final DocumentBusy? busy;
}

/// ★ Açık belge oturumunu yönetir: açma, sayfa işlemleri, içerik ekleme,
/// geri al / yinele, birleştirme ve kaydetme.
///
/// Arayüz belgeyi doğrudan değiştirmez; her işlem buradan geçer. Her işlem yeni
/// bir değişmez [EditSession] üretir ve geçmişe eklenir.
class DocumentController extends Notifier<DocumentState> {
  PdfEngine get _engine => ref.read(pdfEngineProvider);

  UndoHistory<EditSession>? _history;

  /// En son kaydedilmiş (veya açılmış) anlık görüntü; "kirli" hesabı için.
  EditSession? _saved;

  /// Sürükleme gibi sürekli düzenlemelerde başlangıç durumu.
  EditSession? _transientBase;

  @override
  DocumentState build() => const DocumentState();

  EditSession? get session => _history?.present;

  // ================================================================ Açma / kapatma

  /// [path] dosyasını açar. Başarılıysa `null`, değilse hatayı döndürür.
  Future<AppFailure?> open(String path, {required PasswordPrompt promptPassword}) async {
    try {
      await ref.read(pdfFileValidatorProvider).ensureReadablePdf(path);
      final source = await _engine.open(path, promptPassword: promptPassword);
      if (!ref.mounted) {
        await _engine.close(source.id);
        return null;
      }
      final previous = session;
      await _startSession(EditSession.fromSource(source));
      if (previous != null) _releaseLater(previous);

      // Son açılanlara ekle (yalnızca cihazda saklanır).
      unawaited(
        ref
            .read(recentFilesControllerProvider.notifier)
            .recordOpened(path: source.path, name: source.fileName, pageCount: source.pageCount),
      );
      return null;
    } on AppFailure catch (failure) {
      return failure;
    } catch (error) {
      return OpenFailedFailure(error);
    }
  }

  Future<void> _startSession(EditSession session) async {
    await _engine.createView(session.viewId);
    _engine.updateView(session.viewId, _specs(session));
    _history = UndoHistory(session);
    _saved = session;
    _transientBase = null;
    _emit();
  }

  /// Açık belgeyi kapatır.
  void close() {
    final previous = session;
    if (previous == null) return;
    _history = null;
    _saved = null;
    state = const DocumentState();
    _releaseLater(previous);
  }

  /// Eski belgeleri, onları gösteren widget'lar ağaçtan kalktıktan SONRA kapat.
  void _releaseLater(EditSession s) {
    final engine = _engine;
    Future<void> release() async {
      await engine.disposeView(s.viewId);
      for (final id in s.sources.keys) {
        await engine.close(id);
      }
    }

    _afterFrame(() => unawaited(release()));
  }

  // ================================================================ Düzenleme komutları

  void deletePages(Set<String> pageIds) => _apply((s) => s.deletePages(pageIds));

  void rotatePages(Set<String> pageIds, int turns) => _apply((s) => s.rotatePages(pageIds, turns));

  void movePages(Set<String> pageIds, int targetIndex) => _apply((s) => s.movePages(pageIds, targetIndex));

  void upsertOverlay(String pageId, PageOverlay overlay) => _apply((s) => s.upsertOverlay(pageId, overlay));

  void removeOverlay(String pageId, String overlayId) => _apply((s) => s.removeOverlay(pageId, overlayId));

  void addImageOverlay(String pageId, ImageOverlay overlay, ImageAsset asset) =>
      _apply((s) => s.addImage(overlay.assetId, asset).upsertOverlay(pageId, overlay));

  /// Sürekli düzenleme (ör. sürükleyerek taşıma) başlar: ara adımlar geçmişe eklenmez.
  void beginTransientEdit() => _transientBase ??= session;

  /// Sürekli düzenleme sırasındaki ara adım.
  void updateTransient(EditSession Function(EditSession) change) {
    final history = _history;
    if (history == null) return;
    _transientBase ??= history.present;
    history.replace(change(history.present));
    _emit();
  }

  /// Sürekli düzenleme biter: başlangıçtan sona TEK geri alma adımı oluşur.
  void endTransientEdit() {
    final history = _history;
    final base = _transientBase;
    _transientBase = null;
    if (history == null || base == null) return;
    final finalState = history.present;
    history.replace(base);
    history.push(finalState);
    _emit();
  }

  void undo() {
    final history = _history;
    if (history == null || !history.canUndo) return;
    _sync(history.undo());
  }

  void redo() {
    final history = _history;
    if (history == null || !history.canRedo) return;
    _sync(history.redo());
  }

  void _apply(EditSession Function(EditSession) change) {
    final history = _history;
    if (history == null) return;
    final next = change(history.present);
    if (identical(next, history.present)) return;
    history.push(next);
    _sync(next);
  }

  void _sync(EditSession s) {
    _engine.updateView(s.viewId, _specs(s));
    _emit();
  }

  void _emit() {
    final history = _history;
    state = DocumentState(
      session: history?.present,
      canUndo: history?.canUndo ?? false,
      canRedo: history?.canRedo ?? false,
      isDirty: history != null && !identical(history.present, _saved),
    );
  }

  static List<PageSpec> _specs(EditSession s) => [for (final p in s.pages) p.viewKey];

  // ================================================================ Birleştirme

  /// Başka bir PDF'in sayfalarını [index] konumuna ekler (varsayılan: sona).
  Future<AppFailure?> insertDocument(String path, {required PasswordPrompt promptPassword, int? index}) async {
    if (session == null) return null;
    state = DocumentState(
      session: state.session,
      canUndo: state.canUndo,
      canRedo: state.canRedo,
      isDirty: state.isDirty,
      busy: DocumentBusy.merging,
    );
    try {
      await ref.read(pdfFileValidatorProvider).ensureReadablePdf(path);
      final source = await _engine.open(path, promptPassword: promptPassword);
      _apply((s) => s.insertSource(source, index: index));
      return null;
    } on AppFailure catch (failure) {
      return failure;
    } catch (error) {
      return OpenFailedFailure(error);
    } finally {
      if (ref.mounted) _emit();
    }
  }

  // ================================================================ Kaydetme

  /// Seçili sayfaları (içerikleriyle) [nearPath] yakınında geçici PDF'e yazar.
  /// "Farklı kaydet", "Sayfaları ayrı dosyaya çıkar" ve mobil kaydetme kullanır.
  Future<String> exportToTemp({required String nearPath, Set<String>? pageIds}) async {
    final s = session;
    if (s == null) throw StateError('Açık belge yok');
    final plan = await ref.read(exportPlanBuilderProvider).build(s, pageIds: pageIds);
    return _engine.exportToTemp(plan, nearPath: nearPath);
  }

  /// Mevcut sürümü "kaydedildi" olarak işaretler (ör. mobilde sistem iletişim kutusuyla kaydettikten sonra).
  void markSaved() {
    _saved = session;
    _emit();
  }

  /// Değişiklikleri ORİJİNAL dosyanın üzerine yazar. (Onay arayüz katmanında alınır.)
  ///
  /// Adımlar: geçici dosyaya yaz → belgeyi kapat (Windows dosya kilidi) → geçici
  /// dosyayı yerine taşı → kaydedilen dosyayı yeniden aç. Taşıma başarısız olursa
  /// orijinal dosya değişmediği için düzenlemeler kaybolmadan geri yüklenir.
  Future<AppFailure?> saveOverwrite() => saveTo(session?.primary.path ?? '');

  /// Belgeyi [destination] yoluna kaydeder ve kaydedilen dosyayla çalışmaya devam eder.
  Future<AppFailure?> saveTo(String destination) async {
    final s = session;
    if (s == null || destination.isEmpty) return null;
    final dirtyBefore = state.isDirty;
    _setBusy(DocumentBusy.saving);

    String temp;
    try {
      temp = await exportToTemp(nearPath: destination);
    } catch (error) {
      _emit();
      return SaveFailedFailure(error);
    }

    // Görüntüyü boşalt ve dosya tutamaçlarını kapat (üzerine yazabilmek için).
    _history = null;
    state = const DocumentState(busy: DocumentBusy.saving);
    await _endOfFrame();
    await _engine.disposeView(s.viewId);
    for (final id in s.sources.keys) {
      await _engine.close(id);
    }

    try {
      await SafeFileWriter.commit(temp, destination);
    } catch (error) {
      await SafeFileWriter.discard(temp);
      // Orijinal dosyalar değişmedi: yeniden açıp düzenlemeleri geri yükle.
      final restored = await _restore(s);
      if (restored != null) {
        _history = UndoHistory(restored);
        _saved = dirtyBefore ? null : restored;
        await _engine.createView(restored.viewId);
        _sync(restored);
      } else {
        _emit();
      }
      return SaveFailedFailure(error, fileLocked: true);
    }

    // Kaydedilen dosyayı açıp yeni oturuma geç.
    try {
      final reopened = await _engine.open(destination, promptPassword: (_) async => null);
      await _startSession(EditSession.fromSource(reopened));
      unawaited(
        ref
            .read(recentFilesControllerProvider.notifier)
            .recordOpened(path: reopened.path, name: reopened.fileName, pageCount: reopened.pageCount),
      );
      return null;
    } catch (error) {
      _emit();
      return OpenFailedFailure(error);
    }
  }

  /// Kaynakları aynı yollardan yeniden açar ve oturumu onlara bağlar.
  Future<EditSession?> _restore(EditSession s) async {
    try {
      final replacements = <String, SourceDocument>{};
      for (final source in s.sources.values) {
        if (!File(source.path).existsSync()) return null;
        replacements[source.id] = await _engine.open(source.path, promptPassword: (_) async => null);
      }
      final primary = replacements[s.primarySourceId]!;
      return s.remapSources(replacements, viewId: 'view-${primary.id}');
    } catch (_) {
      return null;
    }
  }

  void _setBusy(DocumentBusy busy) => state = DocumentState(
    session: state.session,
    canUndo: state.canUndo,
    canRedo: state.canRedo,
    isDirty: state.isDirty,
    busy: busy,
  );

  /// [destination] açık kaynaklardan birinin yolu mu?
  bool isOpenSource(String destination) {
    final s = session;
    if (s == null) return false;
    final target = _normalize(destination);
    return s.sources.values.any((src) => _normalize(src.path) == target);
  }

  static String _normalize(String path) {
    final n = p.normalize(p.absolute(path));
    return Platform.isWindows || Platform.isMacOS ? n.toLowerCase() : n;
  }

  // ================================================================ Yardımcılar

  void _afterFrame(VoidCallback action) {
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.idle && !binding.hasScheduledFrame) {
      action();
    } else {
      binding.addPostFrameCallback((_) => action());
    }
  }

  Future<void> _endOfFrame() {
    final completer = Completer<void>();
    _afterFrame(completer.complete);
    return completer.future;
  }
}

final documentControllerProvider = NotifierProvider<DocumentController, DocumentState>(DocumentController.new);

/// Kısayol: yalnızca oturum (çoğu widget sadece bunu izler).
final editSessionProvider = Provider<EditSession?>((ref) => ref.watch(documentControllerProvider).session);
