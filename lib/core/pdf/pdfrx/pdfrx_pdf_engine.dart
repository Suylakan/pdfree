import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../../errors/app_failure.dart';
import '../../files/safe_file_writer.dart';
import '../export/export_plan.dart';
import '../models/source_document.dart';
import '../pdf_engine.dart';
import 'overlay_writer_task.dart';

/// [PdfEngine]'in pdfrx (PDFium) uygulaması.
///
/// PDFium çağrıları pdfrx'in kendi arka plan isolate'inde çalışır; bu yüzden
/// büyük belgelerde bile arayüz donmaz.
class PdfrxPdfEngine implements PdfEngine {
  final Map<String, PdfDocument> _documents = {};
  final Map<String, _ViewState> _views = {};
  int _nextId = 0;

  @override
  Future<SourceDocument> open(String path, {required PasswordPrompt promptPassword}) async {
    final fileName = p.basename(path);
    var attempt = 0;
    var cancelled = false;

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
    final int fileSize;
    try {
      fileSize = await File(path).length();
    } catch (_) {
      await document.dispose();
      rethrow;
    }

    // Kalan sayfaların ölçülerini arka planda yükle (güvenli, tekrar çağrılabilir).
    unawaited(document.loadPagesProgressively());

    final id = 'src-${_nextId++}';
    _documents[id] = document;

    return SourceDocument(
      id: id,
      path: path,
      fileName: fileName,
      pageCount: document.pages.length,
      isEncrypted: document.isEncrypted,
      fileSize: fileSize,
    );
  }

  /// Kaynak belge (yalnızca sunum katmanı ve testler kullanır).
  PdfDocument? documentOf(String sourceId) => _documents[sourceId];

  /// Ekrandaki birleşik görünüm belgesi.
  PdfDocument? viewDocument(String viewId) => _views[viewId]?.document;

  @override
  Future<void> close(String sourceId) async {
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

  PdfPage _pageFor(PageSpec spec) => _rotated(_sourcePage(spec), spec.quarterTurns);

  /// Kaynak belgedeki GÜNCEL sayfa nesnesi.
  PdfPage _sourcePage(PageSpec spec) {
    final document = _documents[spec.sourceId];
    if (document == null) throw StateError('Kaynak belge kapalı: ${spec.sourceId}');
    return document.pages[spec.sourceIndex];
  }

  static PdfPage _rotated(PdfPage page, int quarterTurns) =>
      quarterTurns == 0 ? page : page.rotatedBy(PdfPageRotation.values[quarterTurns & 3]);

  // ------------------------------------------------------------------ Dışa aktarma

  @override
  Future<String> exportToTemp(ExportPlan plan, {required String nearPath}) async {
    // Döndürme bilgisi doğru okunsun diye ilgili kaynakların tüm sayfaları yüklenmiş olmalı.
    for (final id in plan.pages.map((p) => p.sourceId).toSet()) {
      final doc = _documents[id];
      if (doc == null) throw StateError('Kaynak belge kapalı: $id');
      await doc.loadPagesProgressively();
    }

    final out = await PdfDocument.createNew(sourceName: 'pdfree-export-${_nextId++}');
    try {
      // 1) Sayfaları kaynaklardan kayıpsız içe aktar (PDFium FPDF_ImportPages).
      out.pages = [
        for (final page in plan.pages)
          _pageFor((sourceId: page.sourceId, sourceIndex: page.sourceIndex, quarterTurns: page.quarterTurns)),
      ];
      await out.assemble();

      // 2) İşaretleme / metin / resim / imzaları PDFium worker'ında yaz.
      if (plan.hasContent) {
        final runner = PdfrxEntryFunctions.instance;
        if (runner is! PdfrxCooperativeTaskRunner) {
          throw UnsupportedError('Bu platformda içerik yazma desteklenmiyor.');
        }
        final message = OverlayWriteMessage(
          pages: [
            for (var i = 0; i < plan.pages.length; i++)
              if (plan.pages[i].ops.isNotEmpty) (i, plan.pages[i].ops),
          ],
          fontBytes: plan.fontBytes,
        );
        await (runner as PdfrxCooperativeTaskRunner).computeCooperativeTask(
          createOverlayWriteTask,
          message,
          document: out,
        );
      }

      // 3) Geçici dosyaya parça parça yaz (bellek sınırlı).
      return await SafeFileWriter.writeTemp(
        nearPath: nearPath,
        write: (sink) => out.saveTo((buffer, position) async {
          await sink.writeFrom(buffer);
          return buffer.length;
        }),
      );
    } finally {
      await out.dispose();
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
