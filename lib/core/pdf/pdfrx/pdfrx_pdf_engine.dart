import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:pdfium_flutter/pdfium_flutter.dart' show FPDF_DOCUMENT;
import 'package:pdfrx/pdfrx.dart';

import '../../errors/app_failure.dart';
import '../../files/safe_file_writer.dart';
import '../export/export_plan.dart';
import '../models/form_field.dart';
import '../models/glyph_directions.dart';
import '../models/source_document.dart';
import '../pdf_engine.dart';
import '../postprocess/pdf_text_patch.dart';
import '../postprocess/rewriter_post_processor.dart';
import '../text_lines.dart';
import 'form_read_task.dart';
import 'native_export_task.dart';
import 'native_util.dart';
import 'text_objects_native.dart';
import 'text_replace_native.dart';

/// [PdfEngine]'in pdfrx (PDFium) uygulaması.
///
/// PDFium çağrıları pdfrx'in kendi arka plan isolate'inde çalışır; bu yüzden
/// büyük belgelerde bile arayüz donmaz.
class PdfrxPdfEngine implements PdfEngine {
  PdfrxPdfEngine({PdfPostProcessor? postProcessor}) : _postProcess = postProcessor ?? rewriterPostProcessor;

  final Map<String, PdfDocument> _documents = {};
  final Map<String, _SourceFile> _files = {};
  final Map<String, _ViewState> _views = {};
  final PdfPostProcessor _postProcess;
  int _nextId = 0;

  @override
  Future<SourceDocument> open(String path, {required PasswordPrompt promptPassword}) async {
    final fileName = p.basename(path);
    var attempt = 0;
    var cancelled = false;
    String? given;

    final PdfDocument document;
    try {
      document = await PdfDocument.openFile(
        path,
        // pdfrx önce boş şifreyle dener; olmazsa bu fonksiyonu doğru şifre
        // gelene ya da null dönene kadar tekrar tekrar çağırır.
        passwordProvider: () async {
          attempt++;
          final password = await promptPassword(PasswordRequest(fileName: fileName, attempt: attempt));
          if (password == null) cancelled = true;
          given = password;
          return password;
        },
        // Büyük belgelerde yalnızca ilk sayfa hemen yüklenir, gerisi arka planda.
        useProgressiveLoading: true,
      );
    } on PdfPasswordException {
      if (cancelled) throw const PasswordCancelledFailure();
      rethrow;
    }

    // Boyut, belge kaydedilmeden ÖNCE okunur: hata olursa tutamaç sızmasın.
    final FileStat stat;
    try {
      stat = await File(path).stat();
      if (stat.type == FileSystemEntityType.notFound) throw FileSystemException('Dosya yok', path);
    } catch (_) {
      await document.dispose();
      rethrow;
    }
    final fileSize = stat.size;

    // Kalan sayfaların ölçülerini arka planda yükle (güvenli, tekrar çağrılabilir).
    unawaited(document.loadPagesProgressively());

    // Sahip şifresiyle mi açıldı? (Tam izinler ≠ kullanıcı izinleri)
    var ownerAccess = false;
    if (document.isEncrypted && given != null && given!.isNotEmpty) {
      try {
        final (all, user) = await document.useNativeDocumentHandle(_permissionPair);
        ownerAccess = all != user;
      } catch (_) {
        // Bilinemiyorsa kullanıcı şifresi sayılır.
      }
    }

    final id = 'src-${_nextId++}';
    _documents[id] = document;
    // Kaydederken dosya diskten bağımsız olarak yeniden açılır; şifre yalnızca bellekte.
    _files[id] = _SourceFile(path, document.isEncrypted ? given : null, stat.size, stat.modified);

    return SourceDocument(
      id: id,
      path: path,
      fileName: fileName,
      pageCount: document.pages.length,
      isEncrypted: document.isEncrypted,
      fileSize: fileSize,
      ownerAccess: ownerAccess,
    );
  }

  /// Kaynak belge (yalnızca sunum katmanı ve testler kullanır).
  PdfDocument? documentOf(String sourceId) => _documents[sourceId];

  /// Ekrandaki birleşik görünüm belgesi.
  PdfDocument? viewDocument(String viewId) => _views[viewId]?.document;

  @override
  Future<void> close(String sourceId) async {
    _files.remove(sourceId);
    final document = _documents.remove(sourceId);
    await document?.dispose();
  }

  Future<void> closeAll() async {
    final views = _views.values.toList();
    _views.clear();
    for (final v in views) {
      await v.document.dispose();
    }
    final documents = _documents.values.toList();
    _documents.clear();
    _files.clear();
    for (final d in documents) {
      await d.dispose();
    }
  }

  // ------------------------------------------------------------------ Görünüm belgesi

  @override
  Future<void> createView(String viewId) async {
    if (_views.containsKey(viewId)) return;
    _views[viewId] = _ViewState(await PdfDocument.createNew(sourceName: 'pdfree-$viewId'));
  }

  @override
  void updateView(String viewId, List<PageSpec> pages) {
    final view = _views[viewId];
    if (view == null) return; // görünüm kapatılmış
    view.document.pages = [for (final spec in pages) _viewPage(view, spec)];
    view.cache.removeWhere((spec, _) => !pages.contains(spec));
  }

  /// Aynı tarifli sayfa için hep AYNI nesneyi verir: pdfrx değişmeyenleri yeniden çizmez.
  ///
  /// Ama kaynak sayfa nesnesi değiştiyse (ilerlemeli yükleme, ölçülmemiş yer tutucuyu
  /// tahmini boyut / dönüşle açar, sonra gerçeğiyle değiştirir) önbellek yenilenir;
  /// yoksa her düzenlemede görüntüleyiciye eski yer tutucu geri verilirdi.
  PdfPage _viewPage(_ViewState view, PageSpec spec) {
    final source = _sourcePage(spec);
    final cached = view.cache[spec];
    if (cached != null && identical(cached.source, source)) return cached.shown;
    final shown = _rotated(source, spec.quarterTurns);
    view.cache[spec] = (source: source, shown: shown);
    return shown;
  }

  @override
  Future<void> disposeView(String viewId) async {
    final view = _views.remove(viewId);
    await view?.document.dispose();
  }

  /// Kaynak belgedeki GÜNCEL sayfa nesnesi.
  PdfPage _sourcePage(PageSpec spec) {
    final document = _documents[spec.sourceId];
    if (document == null) throw StateError('Kaynak belge kapalı: ${spec.sourceId}');
    return document.pages[spec.sourceIndex];
  }

  static PdfPage _rotated(PdfPage page, int quarterTurns) =>
      quarterTurns == 0 ? page : page.rotatedBy(PdfPageRotation.values[quarterTurns & 3]);

  // ------------------------------------------------------------------ Form alanları

  @override
  Future<FormInfo> readForm(String sourceId) async {
    final file = _files[sourceId];
    if (file == null) return FormInfo.empty;
    final widgets = await _runner.computeCooperativeTask(createFormReadTask, NativeSource(file.path, file.password));
    return FormInfo(widgets);
  }

  @override
  Future<List<PdfTextObject>> readTextObjects(String sourceId, int pageIndex) async {
    final file = _files[sourceId];
    if (file == null) return const [];
    return _runner.computeCooperativeTask(createTextObjectsReadTask, (NativeSource(file.path, file.password), pageIndex));
  }

  @override
  Future<GlyphDirections> readGlyphDirections(String sourceId, int pageIndex) async {
    final document = _documents[sourceId];
    if (document == null) return GlyphDirections.none;
    return _runner.computeCooperativeTask(createGlyphDirectionsReadTask, pageIndex, document: document);
  }

  // ------------------------------------------------------------------ Dışa aktarma

  static PdfrxCooperativeTaskRunner get _runner {
    final runner = PdfrxEntryFunctions.instance;
    if (runner is! PdfrxCooperativeTaskRunner) {
      throw UnsupportedError('Bu platformda PDF yazma desteklenmiyor.');
    }
    return runner as PdfrxCooperativeTaskRunner;
  }

  @override
  Future<String> exportToTemp(ExportPlan plan, {required String nearPath, void Function(double)? onProgress}) async {
    // Ara dosyalar yalnızca bu kullanıcıya açık özel bir klasörde (şifresi çözülmüş içerik).
    final work = await Directory.systemTemp.createTemp('pdfree-work-');
    try {
      final sources = await _nativeSources(plan, work);
      final temp = await SafeFileWriter.reserveTemp(nearPath: nearPath);

      // Son işlem gerekmiyorsa PDFium çıktısı doğrudan kullanılır (daha hızlı, daha az risk).
      if (!_needsPostProcess(plan)) {
        try {
          await _runNative(plan, sources, temp, baseId: plan.baseSourceId);
          await _validate(temp, plan.pages.length, null);
        } catch (_) {
          await SafeFileWriter.discard(temp);
          rethrow;
        }
        onProgress?.call(1);
        return temp;
      }

      final raw = p.join(work.path, 'raw.pdf');
      final List<PageTextPatch> patches;
      try {
        patches = await _runNative(plan, sources, raw, baseId: plan.baseSourceId);
      } catch (_) {
        await SafeFileWriter.discard(temp);
        rethrow;
      }
      onProgress?.call(0.3);
      try {
        try {
          await _postProcess(
            raw,
            temp,
            password: plan.password,
            compression: plan.compression,
            textPatches: patches,
            onProgress: onProgress == null ? null : (v) => onProgress(0.3 + v * 0.65),
          );
          await _validate(temp, plan.pages.length, plan.password);
        } on TextPatchException catch (e) {
          throw TextEditUnsupportedException(e.pageIndex);
        } catch (_) {
          // Son işlem başarısız: şifre istenmişse şifresiz dosya ÜRETİLMEZ.
          if (plan.password?.isNotEmpty ?? false) rethrow;
          // Yedek yol: katalog olmadan, yalnızca gereken sayfalarla yeni belge (yer imleri /
          // formlar kaybolur). Ortak kaynak artıkları için yine temizleyiciden geçirilir;
          // o da olmazsa ham çıktı son çare olarak kullanılır.
          final fallback = p.join(work.path, 'fallback.pdf');
          final fallbackPatches = await _runNative(plan, sources, fallback, baseId: null);
          try {
            await _postProcess(fallback, temp, compression: plan.compression, textPatches: fallbackPatches);
            await _validate(temp, plan.pages.length, null);
          } on TextPatchException catch (e) {
            throw TextEditUnsupportedException(e.pageIndex);
          } catch (_) {
            // Ham çıktıda metin düzenlemeleri henüz uygulanmamıştır: öyle kaydedilemez.
            if (fallbackPatches.isNotEmpty) rethrow;
            await File(fallback).copy(temp);
            await _validate(temp, plan.pages.length, null);
          }
        }
      } catch (_) {
        await SafeFileWriter.discard(temp);
        rethrow;
      }
      onProgress?.call(1);
      return temp;
    } finally {
      await _deleteQuietly(work);
    }
  }

  /// PDFium çıktısının temizlenmesi gerekiyor mu?
  ///
  /// - Ana belgeden sayfa çıkarıldıysa: PDFium silinen sayfanın içeriğini dosyada
  ///   bırakır (gizlilik); temizlenmeli.
  /// - Form değiştiyse: alanların ESKİ görünümleri (eski değerler) sahipsiz nesne olarak kalır.
  /// - Özgün metin düzenlendiyse, şifre ya da sıkıştırma istendiyse.
  bool _needsPostProcess(ExportPlan plan) {
    if (plan.password?.isNotEmpty ?? false) return true;
    if (plan.compression != CompressionLevel.none) return true;
    if (plan.formEdits.isNotEmpty) return true;
    // Özgün metin düzenlemeleri son işlemde uygulanır; eski metnin akışı da orada atılır.
    if (plan.pages.any((page) => page.ops.any((op) => op is ReplaceTextOp))) return true;
    // Herhangi bir kaynaktan (ana belge ya da birleştirilen dosya) yalnızca bazı sayfalar
    // alındıysa: PDFium sayfa içe aktarırken ortak /Resources sözlüğünü TÜMÜYLE kopyalar,
    // atılan sayfaların resimleri de gelir; temizlenmeli.
    final used = <String, Set<int>>{};
    for (final page in plan.pages) {
      if (!page.isBlank) (used[page.sourceId] ??= {}).add(page.sourceIndex);
    }
    final base = plan.baseSourceId;
    if (base != null) used.putIfAbsent(base, () => {});
    for (final MapEntry(key: id, value: indexes) in used.entries) {
      final total = _documents[id]?.pages.length ?? 0;
      if (indexes.length < total) return true;
    }
    return false;
  }

  /// Plan için gereken kaynak dosyaları. Disktekinden emin olunamayan kaynak (silinmiş,
  /// taşınmış ya da açıldıktan sonra değişmiş) bellekteki kopyasından [work] klasörüne yazılır.
  Future<Map<String, NativeSource>> _nativeSources(ExportPlan plan, Directory work) async {
    final ids = <String>{
      if (plan.baseSourceId != null) plan.baseSourceId!,
      for (final page in plan.pages)
        if (!page.isBlank) page.sourceId,
    };
    final result = <String, NativeSource>{};
    for (final id in ids) {
      final file = _files[id];
      final doc = _documents[id];
      if (file == null || doc == null) throw StateError('Kaynak belge kapalı: $id');
      if (await file.isUnchanged()) {
        result[id] = NativeSource(file.path, file.password);
      } else if (await File(file.path).exists()) {
        // Dosya açıkken YERİNDE değiştirilmiş olabilir: PDFium nesneleri gerektikçe o
        // dosyadan okuduğu için bellekteki kopya da karışık (bozuk) çıkar. Bozuk dosya
        // yazmak yerine dur; kullanıcıya belgeyi yeniden açmasını söyle.
        throw SourceChangedException(file.path);
      } else {
        // Silinmiş / taşınmış: açık tutamaç hâlâ eski içeriği gösterir, bellekten yazılabilir.
        final copy = p.join(work.path, 'src-${result.length}.pdf');
        await File(copy).writeAsBytes(await doc.encodePdf(removeSecurity: true), flush: true);
        result[id] = NativeSource(copy, null);
      }
    }
    return result;
  }

  Future<List<PageTextPatch>> _runNative(ExportPlan plan, Map<String, NativeSource> sources, String outPath, {String? baseId}) async {
    final job = NativeExportJob(
      sources: sources,
      baseId: baseId,
      outPath: outPath,
      formEdits: baseId == null ? const [] : plan.formEdits,
      fontBytes: plan.fontBytes,
      pages: [
        for (final page in plan.pages)
          page.isBlank
              ? NativeExportPage(blankWidth: page.blankSize!.width, blankHeight: page.blankSize!.height)
              : NativeExportPage(sourceId: page.sourceId, sourceIndex: page.sourceIndex, quarterTurns: page.quarterTurns),
      ],
      ops: [
        for (var i = 0; i < plan.pages.length; i++)
          if (plan.pages[i].ops.isNotEmpty) (i, plan.pages[i].ops),
      ],
    );
    final result = await _runner.computeCooperativeTask(createNativeExportTask, job);
    final error = result.error;
    if (error == null) return result.textPatches;
    if (isTextEditMismatch(error)) throw const TextEditMismatchException();
    if (isTextEditGlyphs(error)) throw const TextEditGlyphException();
    throw PdfException(error);
  }

  /// Üretilen dosya PDFium ile açılıp sayfa sayısı doğrulanır (bozuk dosya asla kaydedilmez).
  Future<void> _validate(String path, int expectedPages, String? password) async {
    final hasPassword = password != null && password.isNotEmpty;
    // pdfrx, sağlayıcı null dönene kadar tekrar sorar: şifre YALNIZCA bir kez verilir,
    // yanlışsa (ör. şifreleyiciyle uyuşmazlık) sonsuz döngü yerine hata alınır.
    var asked = false;
    final doc = await PdfDocument.openFile(
      path,
      passwordProvider: hasPassword
          ? () {
              if (asked) return null;
              asked = true;
              return password;
            }
          : null,
      firstAttemptByEmptyPassword: !hasPassword,
    );
    try {
      if (doc.pages.length != expectedPages) {
        throw PdfException('Doğrulama: ${doc.pages.length} sayfa, beklenen $expectedPages');
      }
    } finally {
      await doc.dispose();
    }
  }

  static Future<void> _deleteQuietly(Directory dir) async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {
      // Silinemezse sorun değil; klasör yalnızca bu kullanıcıya açık.
    }
  }
}

/// (Sahip izinleriyle görülen izinler, yalnızca kullanıcı izinleri) — PDFium worker'ında.
(int, int) _permissionPair(int handle) {
  final doc = FPDF_DOCUMENT.fromAddress(handle);
  return (pdfium.FPDF_GetDocPermissions(doc), pdfium.FPDF_GetDocUserPermissions(doc));
}

/// Açılan kaynağın diskteki hâli (kaydederken bağımsız olarak yeniden açmak için).
class _SourceFile {
  _SourceFile(this.path, this.password, this.size, this.modified);

  final String path;
  final String? password;
  final int size;
  final DateTime modified;

  /// Dosya hâlâ açıldığı andaki gibi mi?
  Future<bool> isUnchanged() async {
    try {
      final stat = await File(path).stat();
      return stat.type == FileSystemEntityType.file && stat.size == size && stat.modified == modified;
    } on FileSystemException {
      return false;
    }
  }
}

class _ViewState {
  _ViewState(this.document);

  final PdfDocument document;

  /// Tarif → (üretildiği kaynak sayfa nesnesi, görünümde gösterilen sayfa).
  final Map<PageSpec, ({PdfPage source, PdfPage shown})> cache = {};
}

/// pdfrx'e özgü motor (görüntüleyici bu sağlayıcıdan belge tutamacını alır).
final pdfrxEngineProvider = Provider<PdfrxPdfEngine>((ref) {
  final engine = PdfrxPdfEngine();
  ref.onDispose(engine.closeAll);
  return engine;
});

/// İş mantığının kullandığı soyut motor. Testlerde sahte motorla değiştirilir.
final pdfEngineProvider = Provider<PdfEngine>((ref) => ref.watch(pdfrxEngineProvider));
