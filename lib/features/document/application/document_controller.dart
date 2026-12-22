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
import '../../../core/pdf/export/export_plan.dart';
import '../../../core/pdf/models/form_field.dart';
import '../../../core/pdf/pdf_password.dart';
import '../../../core/utils/ids.dart';
import '../../../core/pdf/models/page_overlay.dart';
import '../../../core/pdf/models/source_document.dart';
import '../../../core/pdf/pdf_engine.dart';
import '../../../core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import '../../forms/application/form_providers.dart';
import '../../home/application/recent_files_controller.dart';
import '../domain/edit_session.dart';
import 'export_plan_builder.dart';

final pdfFileValidatorProvider = Provider<PdfFileValidator>((ref) => const PdfFileValidator());

/// Geçici dosyayı hedefin yerine taşıyan işlem.
typedef FileCommitter = Future<void> Function(String tempPath, String destination);

/// Testlerde "dosya kilitli" gibi hata senaryoları için değiştirilebilir.
final fileCommitterProvider = Provider<FileCommitter>((ref) => SafeFileWriter.commit);

/// Uzun süren işlem türü (arayüzde ilerleme göstermek için).
enum DocumentBusy { saving, merging }

/// Üzerine yazma başarısız olup belge geri yüklenemediğinde düzenlemelerin
/// kurtarıldığı dosya. [SaveFailedFailure.cause] olarak taşınır.
@immutable
class RecoveredCopy {
  const RecoveredCopy(this.path, this.error);

  /// Kurtarılan dosyanın tam yolu.
  final String path;

  /// Kaydetmeyi başarısız kılan asıl hata.
  final Object error;

  @override
  String toString() => 'RecoveredCopy($path, $error)';
}

/// Düzenleyicinin durumu.
@immutable
class DocumentState {
  const DocumentState({
    this.session,
    this.canUndo = false,
    this.canRedo = false,
    this.isDirty = false,
    this.busy,
    this.isUntitled = false,
  });

  /// `null` = açık belge yok (veya kaydetme sırasında yeniden yükleniyor).
  final EditSession? session;
  final bool canUndo;
  final bool canRedo;

  /// Kaydedilmemiş değişiklik var mı?
  final bool isDirty;
  final DocumentBusy? busy;

  /// Belge henüz hiç kaydedilmedi (taranan / resimlerden oluşturulan).
  final bool isUntitled;
}

/// ★ Açık belge oturumunu yönetir: açma, sayfa işlemleri, içerik ekleme,
/// geri al / yinele, birleştirme ve kaydetme.
///
/// Arayüz belgeyi doğrudan değiştirmez; her işlem buradan geçer. Her işlem yeni
/// bir değişmez [EditSession] üretir ve geçmişe eklenir.
///
/// Kaydetme ÖZELDİR: sürerken düzenleme, geri al / yinele, birleştirme, kapatma
/// ve ikinci bir kaydetme yapılamaz (yapılanlar sessizce yok sayılır ya da beklenir).
class DocumentController extends Notifier<DocumentState> {
  PdfEngine get _engine => ref.read(pdfEngineProvider);

  UndoHistory<EditSession>? _history;

  /// En son kaydedilmiş (veya açılmış) anlık görüntü; "kirli" hesabı için.
  EditSession? _saved;

  /// Sürükleme gibi sürekli düzenlemelerde başlangıç durumu.
  EditSession? _transientBase;

  /// Oturum boyunca açılan TÜM kaynaklar (yalnızca geri al / yinele geçmişinde
  /// kalanlar dahil). Oturum bitince hepsi kapatılır.
  final Map<String, SourceDocument> _sources = {};

  /// Şifreli kaynakların açılırken girilen şifresi (kaynak kimliği → şifre).
  /// Yalnızca bellekte tutulur; kaydetme başarısız olursa dosyayı yeniden açmak için.
  final Map<String, String> _passwords = {};

  /// Sürmekte olan kaydetme (aynı anda yalnızca bir tane).
  Completer<void>? _saveDone;

  bool _merging = false;

  /// Her yeni oturumda / kapatmada artar: bekleyen birleştirme eski oturuma eklenmesin.
  int _generation = 0;

  @override
  DocumentState build() => const DocumentState();

  EditSession? get session => _history?.present;

  /// Kaydetme sürüyor mu? (Bu sırada belge değiştirilemez.)
  bool get isSaving => _saveDone != null;

  /// Sürmekte olan kaydetme bitince tamamlanır (kaydetme yoksa hemen).
  Future<void> waitForSave() async {
    while (_saveDone != null) {
      await _saveDone!.future;
    }
  }

  DocumentBusy? get _busy => _saveDone != null ? DocumentBusy.saving : (_merging ? DocumentBusy.merging : null);

  // ================================================================ Açma / kapatma

  /// Henüz kaydedilmemiş (taranan / resimlerden oluşturulan) belgenin geçici dosyası.
  /// Belge kapanınca klasörüyle birlikte silinir.
  String? _untitledPath;

  /// Açık belge henüz hiç kaydedilmedi mi? ("Kaydet" = "Farklı kaydet")
  bool get isUntitled => _untitledPath != null;

  /// Uygulamanın ürettiği geçici PDF'i ([path], kendi özel klasöründe) "adsız belge"
  /// olarak açar: son açılanlara eklenmez, kaydedilene kadar "değişmiş" sayılır ve
  /// kapatılınca dosya silinir.
  Future<AppFailure?> openUntitled(String path) async {
    final failure = await open(path, promptPassword: (_) async => null, recordRecent: false);
    if (failure == null && ref.mounted && session?.primary.path == path) {
      _untitledPath = path;
      _saved = null; // hiç kaydedilmedi
      _emit();
    } else {
      await _deleteUntitled(path);
    }
    return failure;
  }

  /// Az önce kaydedilmiş [path] dosyasını açar; dosya şifreliyse oturumdaki şifre kullanılır
  /// ("Farklı kaydet"ten sonra yeni dosyayla devam etmek için).
  Future<AppFailure?> openSaved(String path) => open(path, promptPassword: _rememberedPassword(session?.password));

  /// "Farklı kaydet"ten sonra yeni dosyaya geçer; geçiş sürerken belge kilitlidir
  /// (bu arada yapılan düzenlemeler sessizce kaybolmaz). [exported] artık açık oturum
  /// değilse (arada değiştiyse) geçilmez.
  Future<AppFailure?> switchToSaved(String path, EditSession exported) async {
    if (_history == null || _busy != null || !identical(session, exported)) return null;
    _beginSaving();
    try {
      final source = await _openAsSession(_engine, path, password: exported.password);
      return source == null ? OpenFailedFailure(StateError('Kaydedilen dosya açılamadı: $path')) : null;
    } finally {
      _endSaving();
    }
  }

  /// [path] dosyasını açar. Başarılıysa `null`, değilse hatayı döndürür.
  ///
  /// Kaydetme sürüyorsa önce onun bitmesini bekler.
  Future<AppFailure?> open(String path, {required PasswordPrompt promptPassword, bool recordRecent = true}) async {
    final engine = _engine;
    try {
      await waitForSave();
      if (!ref.mounted) return null;
      await ref.read(pdfFileValidatorProvider).ensureReadablePdf(path);
      final (source, password) = await _openSource(engine, path, promptPassword);
      final next = EditSession.fromSource(source);
      try {
        await engine.createView(next.viewId);
      } catch (_) {
        await engine.close(source.id);
        rethrow;
      }
      // Bu arada bir kaydetme başladıysa oturumu onun ortasında değiştirme.
      await waitForSave();
      if (!ref.mounted) {
        await engine.disposeView(next.viewId);
        await engine.close(source.id);
        return null;
      }
      _activate(next, source, password);

      // Son açılanlara ekle (yalnızca cihazda saklanır).
      if (recordRecent) _recordOpened(source);
      return null;
    } on AppFailure catch (failure) {
      return failure;
    } catch (error) {
      return OpenFailedFailure(error);
    }
  }

  /// Kaynağı açar; kullanıcı şifre girdiyse onu da döndürür (yalnızca bellekte tutulur).
  static Future<(SourceDocument, String?)> _openSource(
    PdfEngine engine,
    String path,
    PasswordPrompt promptPassword,
  ) async {
    String? given;
    final source = await engine.open(
      path,
      promptPassword: (request) async => given = await promptPassword(request),
    );
    return (source, source.isEncrypted ? given : null);
  }

  /// Hatırlanan şifreyi yalnızca BİR kez verir (yanlışsa sonsuz döngüye girilmez).
  /// PDFree'nin AES-256 ile kaydettiği dosyalar normalize edilmiş şifreyle açılır; ham
  /// şifre tutmazsa (ör. 127 bayttan uzun) ikinci denemede o verilir.
  static PasswordPrompt _rememberedPassword(String? password) => (request) async {
    if (password == null) return null;
    if (request.attempt == 1) return password;
    final normalized = normalizePdfPassword(password);
    return request.attempt == 2 && normalized.isNotEmpty && normalized != password ? normalized : null;
  };

  void _track(SourceDocument source, String? password) {
    _sources[source.id] = source;
    if (password != null) _passwords[source.id] = password;
  }

  void _recordOpened(SourceDocument source) {
    unawaited(
      ref
          .read(recentFilesControllerProvider.notifier)
          .recordOpened(path: source.path, name: source.fileName, pageCount: source.pageCount),
    );
  }

  /// Görünümü hazırlanmış [next] oturumuna geçer. Önceki oturumun görünümü ve
  /// TÜM kaynakları (geçmişte kalanlar dahil) ekran güncellendikten SONRA kapatılır.
  void _activate(EditSession initial, SourceDocument source, String? password) {
    var next = initial;
    final previousView = _history?.present.viewId;
    final previousSources = _sources.keys.toList();
    final previousUntitled = _untitledPath;
    _untitledPath = null;
    _sources.clear();
    _passwords.clear();
    _track(source, password);
    // Şifreli dosya, kaydedilince de aynı şifreyle korunur (kullanıcı kaldırmadıkça).
    // Sahip şifresiyle açıldıysa o şifre açılış şifresi yapılmaz (kaydederken uyarılır).
    next = next.withPassword(source.ownerAccess ? null : password);
    _engine.updateView(next.viewId, _specs(next));
    _history = UndoHistory(next);
    _saved = next;
    _transientBase = null;
    _merging = false;
    _generation++;
    _emit();
    _releaseLater(previousView, previousSources, untitledPath: previousUntitled);
  }

  /// Açık belgeyi kapatır. Kaydetme sürerken kapatılamaz (arayüz önce bekler).
  void close() {
    if (isSaving) return;
    if (_history == null && _sources.isEmpty) return;
    _discardSession();
  }

  /// Oturumu bitirir; görünüm ve oturumun açtığı TÜM kaynaklar sonra kapatılır.
  void _discardSession() {
    final view = _history?.present.viewId;
    final ids = _sources.keys.toList();
    final untitled = _untitledPath;
    _untitledPath = null;
    _sources.clear();
    _passwords.clear();
    _history = null;
    _saved = null;
    _transientBase = null;
    _merging = false;
    _generation++;
    _emit();
    _releaseLater(view, ids, untitledPath: untitled);
  }

  /// Eski belgeleri, onları gösteren widget'lar ağaçtan kalktıktan SONRA kapat.
  void _releaseLater(String? viewId, List<String> sourceIds, {String? untitledPath}) {
    if (viewId == null && sourceIds.isEmpty && untitledPath == null) return;
    final engine = _engine;
    Future<void> release() async {
      if (viewId != null) await engine.disposeView(viewId);
      for (final id in sourceIds) {
        await engine.close(id);
      }
      // Adsız belgenin geçici dosyası, tutamaçlar kapandıktan SONRA silinir.
      if (untitledPath != null) await _deleteUntitled(untitledPath);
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

  /// OCR sonuçlarını uygular: her sayfanın eski OCR katmanı yenisiyle değişir (tümü tek
  /// geri alma adımı). Boş sonuç eski katmanı kaldırır.
  void applyOcr(Map<String, List<OcrTextLine>> results) => _apply((s) {
    var next = s;
    for (final MapEntry(key: pageId, value: lines) in results.entries) {
      final page = next.pageById(pageId);
      if (page == null) continue;
      for (final old in page.overlays.whereType<OcrTextOverlay>().toList()) {
        next = next.removeOverlay(pageId, old.id);
      }
      if (lines.isNotEmpty) next = next.upsertOverlay(pageId, OcrTextOverlay(id: newId('ocr'), lines: lines));
    }
    return next;
  });

  /// Form alanına değer yazar (tek geri alma adımı).
  void setFormValue(String fieldName, String value) => _apply((s) => s.setFormValue(fieldName, value));

  /// Kaydedilen dosyanın açılış şifresini ayarlar; `null` / boş = şifreyi kaldır.
  void setPassword(String? password) => _apply((s) => s.withPassword(password));

  /// Sürekli düzenleme (ör. sürükleyerek taşıma) başlar: ara adımlar geçmişe eklenmez.
  ///
  /// Başlangıç HER ZAMAN şimdiki durumdur. Yarıda kalmış önceki bir sürükleme
  /// (ör. Esc ile kesilen) varsa önce kendi geri alma adımı olarak işlenir.
  void beginTransientEdit() {
    final history = _history;
    if (history == null || isSaving) return;
    _commitTransient(history);
    _transientBase = history.present;
  }

  /// Sürekli düzenleme sırasındaki ara adım.
  void updateTransient(EditSession Function(EditSession) change) {
    final history = _history;
    if (history == null || isSaving) return;
    _transientBase ??= history.present;
    history.replace(change(history.present));
    _emit();
  }

  /// Sürekli düzenleme biter: başlangıçtan sona TEK geri alma adımı oluşur.
  void endTransientEdit() {
    final history = _history;
    if (history == null || isSaving) return;
    _commitTransient(history);
  }

  /// Sürekli düzenlemeden vazgeçer: oturum başlangıçtaki hâline döner, geçmişe adım
  /// eklenmez (ör. form alanında Esc). Belge önceden temizse temiz kalır.
  void cancelTransientEdit() {
    final history = _history;
    final base = _transientBase;
    if (history == null || base == null || isSaving) return;
    _transientBase = null;
    if (identical(history.present, base)) return;
    history.replace(base);
    _sync(base);
  }

  /// Geçerli durumu geri alma adımı oluşturmadan günceller. Yalnızca görünüşü etkileyen
  /// ayrıntılar içindir (ör. sonradan ölçülen örtü rengi); "değişti" bilgisi aynı kalır.
  void amend(EditSession Function(EditSession) change) {
    final history = _history;
    if (history == null || isSaving) return;
    final before = history.present;
    final next = change(before);
    if (identical(next, before)) return;
    history.replace(next);
    if (identical(_saved, before)) _saved = next;
    if (identical(_transientBase, before)) _transientBase = next;
    _emit();
  }

  /// Bekleyen sürekli düzenlemeyi geçmişe tek adım olarak işler ve başlangıcı sıfırlar.
  void _commitTransient(UndoHistory<EditSession> history) {
    final base = _transientBase;
    if (base == null) return;
    _transientBase = null;
    final finalState = history.present;
    if (identical(base, finalState)) return;
    history.replace(base);
    history.push(finalState);
    _emit();
  }

  void undo() {
    final history = _history;
    if (history == null || isSaving) return;
    _commitTransient(history);
    if (!history.canUndo) return;
    _sync(history.undo());
  }

  void redo() {
    final history = _history;
    if (history == null || isSaving) return;
    _commitTransient(history);
    if (!history.canRedo) return;
    _sync(history.redo());
  }

  void _apply(EditSession Function(EditSession) change) {
    final history = _history;
    if (history == null || isSaving) return;
    _commitTransient(history);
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
      busy: _busy,
      isUntitled: _untitledPath != null,
    );
  }

  static List<PageSpec> _specs(EditSession s) => [for (final p in s.pages) p.viewKey];

  // ================================================================ Birleştirme

  /// Başka bir PDF'in sayfalarını [index] konumuna ekler (varsayılan: sona).
  ///
  /// Kaydetme sürüyorsa önce onun bitmesini bekler.
  Future<AppFailure?> insertDocument(String path, {required PasswordPrompt promptPassword, int? index}) async {
    final engine = _engine;
    await waitForSave();
    if (!ref.mounted || session == null || _busy != null) return null;
    final generation = _generation;
    _merging = true;
    _emit();
    try {
      await ref.read(pdfFileValidatorProvider).ensureReadablePdf(path);
      final (source, password) = await _openSource(engine, path, promptPassword);
      // Bu arada belge kapatıldı ya da başka belgeye geçildiyse ekleme: kaynağı kapat.
      if (!ref.mounted || generation != _generation || _history == null) {
        await engine.close(source.id);
        return null;
      }
      _track(source, password);
      _apply((s) => s.insertSource(source, index: index));
      return null;
    } on AppFailure catch (failure) {
      return failure;
    } catch (error) {
      return OpenFailedFailure(error);
    } finally {
      if (generation == _generation) {
        _merging = false;
        if (ref.mounted) _emit();
      }
    }
  }

  // ================================================================ Kaydetme

  /// Seçili sayfaları (içerikleriyle) [nearPath] yakınında geçici PDF'e yazar.
  /// "Farklı kaydet", "Sayfaları ayrı dosyaya çıkar" ve mobil kaydetme kullanır.
  ///
  /// Çıktı, ana belgenin üzerine kurulur (yer imleri, form alanları korunur);
  /// form değerleri yazılır ve oturumdaki şifre uygulanır.
  Future<String> exportToTemp({
    required String nearPath,
    Set<String>? pageIds,
    CompressionLevel compression = CompressionLevel.none,
    bool keepPassword = true,
    void Function(double progress)? onProgress,
  }) async {
    final current = session;
    if (current == null) throw StateError('Açık belge yok');
    // Yalnızca ekranda işlemek için (ör. sayfaları resme çevirme) şifresiz ara dosya.
    final s = keepPassword ? current : current.withPassword(null);
    final engine = _engine;
    final form = s.formValues.isEmpty ? FormInfo.empty : await ref.read(formInfoProvider(s.primarySourceId).future);
    final plan = await ref.read(exportPlanBuilderProvider).build(s, pageIds: pageIds, form: form, compression: compression);
    return engine.exportToTemp(plan, nearPath: nearPath, onProgress: onProgress);
  }

  /// [task]'ı TEK kaydetme işlemi olarak çalıştırır ("Farklı kaydet", sayfa çıkarma):
  /// bu sırada düzenleme, kapatma ve başka kaydetmeler engellenir.
  ///
  /// Başka bir uzun işlem sürüyorsa çalıştırmaz ve `null` döndürür.
  /// Not: [task] içinden [open] çağrılmamalı (kaydetmenin bitmesini bekler).
  Future<T?> runExclusiveSave<T>(Future<T?> Function() task) async {
    if (_history == null || _busy != null) return null;
    _beginSaving();
    try {
      return await task();
    } finally {
      _endSaving();
    }
  }

  void _beginSaving() {
    final history = _history;
    if (history != null) _commitTransient(history); // yarıda kalan sürükleme de kaydedilsin
    _saveDone = Completer<void>();
    _emit();
  }

  void _endSaving() {
    final done = _saveDone;
    _saveDone = null;
    if (ref.mounted) _emit();
    done?.complete();
  }

  /// Mevcut sürümü "kaydedildi" olarak işaretler (ör. mobilde sistem iletişim kutusuyla kaydettikten sonra).
  void markSaved() {
    _saved = session;
    _emit();
  }

  /// Değişiklikleri ORİJİNAL dosyanın üzerine yazar. (Onay arayüz katmanında alınır.)
  ///
  /// Adımlar: geçici dosyaya yaz → hedefi tutan kaynakları kapat (Windows dosya
  /// kilidi) → geçici dosyayı yerine taşı → kaydedilen dosyayı yeniden aç. Taşıma
  /// başarısız olursa orijinal dosya değişmediği için düzenlemeler (geri al
  /// geçmişiyle birlikte) geri yüklenir.
  Future<AppFailure?> saveOverwrite() => saveTo(session?.primary.path ?? '');

  /// Belgeyi [destination] yoluna kaydeder ve kaydedilen dosyayla çalışmaya devam eder.
  Future<AppFailure?> saveTo(String destination) async {
    if (session == null || destination.isEmpty) return null;
    // Aynı anda tek kaydetme: ikincisi ilkinin kaynaklarını kapatıp sızıntıya yol açardı.
    if (_busy != null) return SaveFailedFailure(StateError('Başka bir işlem sürüyor'));
    _beginSaving();
    try {
      return await _saveTo(destination);
    } finally {
      _endSaving();
    }
  }

  Future<AppFailure?> _saveTo(String destination) async {
    final engine = _engine;
    final commit = ref.read(fileCommitterProvider);
    final history = _history!;
    final s = history.present;

    String temp;
    try {
      temp = await exportToTemp(nearPath: destination);
    } catch (error) {
      return SaveFailedFailure(error);
    }
    // Güvenlik ağı: dışa aktarma sırasında oturum değişmemeli (düzenleme kilitli).
    if (!ref.mounted || !identical(_history, history) || !identical(history.present, s)) {
      await SafeFileWriter.discard(temp);
      return SaveFailedFailure(StateError('Belge kaydetme sırasında değişti'));
    }

    // Yalnızca hedef dosyayı tutan kaynakları kapat (Windows dosya kilidi).
    // Birleştirilen diğer dosyalar açık kalır.
    final target = _normalize(destination);
    final locking = [
      for (final src in _sources.values)
        if (_normalize(src.path) == target) src,
    ];
    if (locking.isNotEmpty) {
      // Görüntüyü ekrandan kaldır; görünüm belgesi bu kaynakların sayfalarını gösteriyor.
      _history = null;
      _emit();
      await _endOfFrame();
      // Kapatma hatası düzenlemeleri kaybettirmemeli: dosya hâlâ kilitliyse taşıma
      // başarısız olur ve oturum aşağıda geri yüklenir.
      try {
        await engine.disposeView(s.viewId);
      } catch (_) {}
      for (final src in locking) {
        _sources.remove(src.id);
        try {
          await engine.close(src.id);
        } catch (_) {}
      }
    }

    try {
      await commit(temp, destination);
    } catch (error) {
      return _recover(history, locking, temp: temp, destination: destination, error: error);
    }

    // Kaydedilen dosyayı (oturumdaki şifreyle) açıp yeni oturuma geç.
    for (final src in locking) {
      _passwords.remove(src.id);
    }
    final reopened = await _openAsSession(engine, destination, password: s.password);
    if (reopened == null) {
      // Dosya kaydedildi ama açılamadı. Kaynakları kapatılmış oturum gösterilemez.
      if (locking.isNotEmpty && ref.mounted) _discardSession();
      return OpenFailedFailure(StateError('Kaydedilen dosya açılamadı: $destination'));
    }
    return null;
  }

  /// [path] dosyasını (biliniyorsa [password] ile) açıp yeni oturum olarak etkinleştirir. Olmazsa `null`.
  Future<SourceDocument?> _openAsSession(PdfEngine engine, String path, {String? password}) async {
    SourceDocument? source;
    try {
      source = await engine.open(path, promptPassword: _rememberedPassword(password));
      final next = EditSession.fromSource(source);
      await engine.createView(next.viewId);
      if (!ref.mounted) return source;
      _activate(next, source, source.isEncrypted ? password : null);
      _recordOpened(source);
      return source;
    } catch (_) {
      if (source != null) await engine.close(source.id);
      return null;
    }
  }

  /// Taşıma başarısız: kapatılan kaynakları yeniden açıp oturumu (geçmişiyle) geri yükler.
  /// Olmazsa düzenlemeler görünür bir kurtarma dosyasına taşınır ve o dosya açılır.
  Future<AppFailure> _recover(
    UndoHistory<EditSession> history,
    List<SourceDocument> closed, {
    required String temp,
    required String destination,
    required Object error,
  }) async {
    if (closed.isEmpty) {
      // Hiçbir şey kapatılmadı: oturum olduğu gibi duruyor.
      await SafeFileWriter.discard(temp);
      return SaveFailedFailure(error, fileLocked: true);
    }
    if (!ref.mounted) return SaveFailedFailure(error, fileLocked: true);

    final restored = await _restore(history, closed);
    if (restored != null) {
      // Geçici dosya ancak geri yükleme başarılı olduktan SONRA silinir.
      await SafeFileWriter.discard(temp);
      return SaveFailedFailure(error, fileLocked: true);
    }

    // Geri yüklenemedi (ör. dosya taşındı / silindi): düzenlemeler kaybolmasın.
    final recovered = await _keepRecovered(temp, destination);
    if (!ref.mounted) return SaveFailedFailure(RecoveredCopy(recovered, error), fileLocked: true);
    _discardSession();
    // Kurtarılan dosyayla devam et. Açılamasa da dosya diskte duruyor; yolu bildirilir.
    await _openAsSession(_engine, recovered, password: history.present.password);
    return SaveFailedFailure(RecoveredCopy(recovered, error), fileLocked: true);
  }

  /// Kapatılan kaynakları aynı yollardan (hatırlanan şifreyle) yeniden açar ve
  /// TÜM geri al / yinele geçmişini yeni kaynaklara bağlar. Başarısızsa `null`.
  Future<UndoHistory<EditSession>?> _restore(UndoHistory<EditSession> history, List<SourceDocument> closed) async {
    final engine = _engine;
    final reopened = <String, SourceDocument>{};
    String? viewId;
    try {
      for (final src in closed) {
        final again = await engine.open(src.path, promptPassword: _rememberedPassword(_passwords[src.id]));
        reopened[src.id] = again;
        // Dosya bu arada başka bir uygulamada değiştiyse düzenlemeler yanlış sayfalara
        // uygulanırdı: geri yükleme başarısız sayılır, düzenlemeler kurtarma dosyasına yazılır.
        if (again.pageCount != src.pageCount) throw StateError('Dosya değişmiş: ${src.path}');
      }
      final primary = reopened[history.present.primarySourceId] ?? reopened.values.first;
      viewId = 'view-${primary.id}';
      await engine.createView(viewId);
    } catch (_) {
      // Kısmen açılanları kapat (sızıntı olmasın).
      for (final src in reopened.values) {
        await engine.close(src.id);
      }
      if (viewId != null) await engine.disposeView(viewId);
      return null;
    }
    if (!ref.mounted) return null;

    final newViewId = viewId;
    final memo = Map<EditSession, EditSession>.identity();
    EditSession remap(EditSession e) => memo[e] ??= e.remapSources(reopened, viewId: newViewId);
    final UndoHistory<EditSession> restored;
    try {
      restored = history.map(remap);
      engine.updateView(newViewId, _specs(restored.present));
    } catch (_) {
      for (final src in reopened.values) {
        await engine.close(src.id);
      }
      await engine.disposeView(newViewId);
      return null;
    }

    for (final src in closed) {
      final password = _passwords.remove(src.id);
      _track(reopened[src.id]!, password);
    }
    final saved = _saved;
    _saved = saved == null ? null : memo[saved];
    _history = restored;
    _sync(restored.present);
    return restored;
  }

  /// Geçici dosyayı hedefin yanına görünür bir adla taşır: `ad (kurtarılan).pdf`.
  /// Taşınamazsa geçici dosyanın kendi yolunu döndürür (dosya silinmez).
  static Future<String> _keepRecovered(String temp, String destination) async {
    final dir = p.dirname(destination);
    final base = p.basenameWithoutExtension(destination);
    for (var i = 1; i <= 50; i++) {
      final candidate = p.join(dir, i == 1 ? '$base (kurtarılan).pdf' : '$base (kurtarılan $i).pdf');
      if (await File(candidate).exists()) continue;
      try {
        await SafeFileWriter.commit(temp, candidate);
        return candidate;
      } on FileSystemException {
        break;
      }
    }
    return temp;
  }

  /// Adsız belgenin geçici dosyasını ve (boşalan) özel klasörünü siler.
  static Future<void> _deleteUntitled(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
      await file.parent.delete();
    } on FileSystemException {
      // Silinemezse sorun değil: sistem geçici klasöründe, yalnızca bu kullanıcıya açık.
    }
  }

  /// [destination] açık kaynaklardan birinin yolu mu? (Geçmişte kalan kaynaklar dahil.)
  bool isOpenSource(String destination) {
    if (_sources.isEmpty) return false;
    final target = _normalize(destination);
    return _sources.values.any((src) => _normalize(src.path) == target);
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
