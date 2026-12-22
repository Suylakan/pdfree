import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:pdfium_flutter/pdfium_flutter.dart';
import 'package:pdfrx/pdfrx.dart' show BackgroundWorkerTask;

import '../export/export_plan.dart';
import '../models/form_field.dart';
import '../postprocess/pdf_text_patch.dart';
import 'native_util.dart';
import 'overlay_writer.dart';

/// Çıktıdaki bir sayfanın tarifi (isolate'e gönderilir).
class NativeExportPage {
  const NativeExportPage({this.sourceId, this.sourceIndex = 0, this.quarterTurns = 0, this.blankWidth, this.blankHeight});

  /// `null` = boş sayfa ([blankWidth] × [blankHeight]).
  final String? sourceId;
  final int sourceIndex;
  final int quarterTurns;
  final double? blankWidth;
  final double? blankHeight;
}

/// Ham PDFium dışa aktarma işi.
class NativeExportJob {
  const NativeExportJob({
    required this.sources,
    required this.pages,
    required this.outPath,
    this.baseId,
    this.formEdits = const [],
    this.ops = const [],
    this.fontBytes,
  });

  /// Kaynak kimliği → dosya.
  final Map<String, NativeSource> sources;

  /// Çıktının üzerine kurulduğu kaynak (katalog korunur). `null` = yeni belge.
  final String? baseId;
  final List<NativeExportPage> pages;

  /// [baseId] belgesinin (düzenleme öncesi) form alanlarına yazılacaklar.
  final List<FormFieldEdit> formEdits;

  /// (çıktı sayfa sırası, içerikler)
  final List<(int, List<ExportOp>)> ops;
  final Uint8List? fontBytes;

  /// PDFium'un tam kaydının yazılacağı dosya (şifresiz ara çıktı).
  final String outPath;
}

/// Dışa aktarmanın sonucu: hata ([error]) ya da son işlemde uygulanacak metin düzenlemeleri.
class NativeExportResult {
  const NativeExportResult(this.error, this.textPatches);

  final String? error;
  final List<PageTextPatch> textPatches;
}

/// `computeCooperativeTask` fabrikası (üst düzey fonksiyon olmalı).
BackgroundWorkerTask<NativeExportResult> createNativeExportTask(NativeExportJob job, int? _) => NativeExportTask(job);

/// Belgeyi ham PDFium ile kurar ve kaydeder.
///
/// Adımlar (her `run` bir adım; arada PDFium worker'ı başka işlere — ör. ekrandaki
/// sayfa çizimine — sıra verir, arayüz donmaz):
/// 1. Ana belgeyi DİSKTEN bağımsız olarak aç (ekrandaki belgeye dokunulmaz) ya da yeni belge oluştur.
/// 2. Form alanlarını PDFium'un form motoruyla doldur (görünümleri PDFium üretir).
/// 3. Diğer kaynaklardan gereken sayfaları TEK seferde içe aktar (ortak fontlar bir kez kopyalanır), boş sayfaları ekle.
/// 4. Kullanılmayan sayfaları sil, kalanları istenen sıraya diz.
/// 5. İşaretleme / metin / resim / imzaları yaz; sayfaları döndür.
/// 6. Tam ve şifresiz kaydet. (Silinen sayfaların artıkları sonra pdf_rewriter ile temizlenir.)
class NativeExportTask extends BackgroundWorkerTask<NativeExportResult> {
  NativeExportTask(this.job);

  final NativeExportJob job;

  FPDF_DOCUMENT? _doc;
  OverlayWriter? _writer;
  String? _error;
  late final List<void Function()> _steps = _plan();
  int _next = 0;

  /// Çıktı sayfası → belgedeki şimdiki sırası (içe aktarmadan sonra doldurulur).
  final List<int> _positions = [];

  List<PageTextPatch> _textPatches = const [];

  @override
  NativeExportResult get result => NativeExportResult(_error, _textPatches);

  @override
  bool run() {
    if (_error != null || _next >= _steps.length) return true;
    try {
      _steps[_next++]();
    } catch (e) {
      _error = '$e';
    }
    return _error != null || _next >= _steps.length;
  }

  @override
  void dispose() {
    _writer?.dispose();
    _writer = null;
    final doc = _doc;
    _doc = null;
    if (doc != null) pdfium.FPDF_CloseDocument(doc);
  }

  FPDF_DOCUMENT get _d => _doc!;

  List<void Function()> _plan() {
    final steps = <void Function()>[_open];
    if (job.baseId != null && job.formEdits.isNotEmpty) steps.add(_fillForms);
    steps.add(_importPages);
    steps.add(_arrange);
    for (final entry in job.ops) {
      if (entry.$2.isNotEmpty) steps.add(() => _writeOverlays(entry.$1, entry.$2));
    }
    // İçeriklerden SONRA: PDFium'un çıkardığı metin sayfanın dönüşüne bağlıdır; düzenlenen
    // satırlar, kaynakta okundukları dönüşle aranmalı.
    if (job.pages.any((p) => p.quarterTurns & 3 != 0)) steps.add(_rotate);
    steps.add(_save);
    return steps;
  }

  void _fail(String message) => throw StateError(message);

  // ------------------------------------------------------------------ 1) Aç

  void _open() {
    final baseId = job.baseId;
    if (baseId == null) {
      _doc = pdfium.FPDF_CreateNewDocument();
    } else {
      final source = job.sources[baseId];
      if (source == null) _fail('Ana kaynak yok: $baseId');
      _doc = loadNativeDocument(source!);
    }
    if (_doc == null) _fail('Belge açılamadı (PDFium hata ${pdfium.FPDF_GetLastError()})');
  }

  // ------------------------------------------------------------------ 2) Formlar

  void _fillForms() {
    final info = calloc<FPDF_FORMFILLINFO>();
    info.ref.version = 1;
    final form = pdfium.FPDFDOC_InitFormFillEnvironment(_d, info);
    // Aynı alanın widget'ları başka sayfalardaysa o sayfalar da yüklenir: PDFium yalnızca
    // yüklü sayfalardaki widget'ların görünümünü yeniden üretir.
    final loaded = <int, FPDF_PAGE>{};
    try {
      if (form == ffi.nullptr) return;
      final count = pdfium.FPDF_GetPageCount(_d);
      for (final edit in job.formEdits) {
        for (final index in {edit.pageIndex, ...edit.relatedPages}) {
          if (index < 0 || index >= count || loaded.containsKey(index)) continue;
          final page = pdfium.FPDF_LoadPage(_d, index);
          if (page == ffi.nullptr) continue;
          pdfium.FORM_OnAfterLoadPage(page, form);
          loaded[index] = page;
        }
      }
      for (final edit in job.formEdits) {
        final page = loaded[edit.pageIndex];
        if (page == null) continue;
        _applyEdit(form, page, edit);
        if (edit is SetTextEdit) _syncDuplicateValues(loaded, edit);
      }
    } finally {
      for (final page in loaded.values) {
        if (form != ffi.nullptr) pdfium.FORM_OnBeforeClosePage(page, form);
        pdfium.FPDF_ClosePage(page);
      }
      if (form != ffi.nullptr) pdfium.FPDFDOC_ExitFormFillEnvironment(form);
      calloc.free(info);
    }
  }

  /// Aynı adla AYRI ayrı yazılmış alanlar (kusurlu ama yaygın): PDFium değeri yalnızca
  /// birinin /V'sine yazar; kendi /V'si olan diğer widget'lara da yazılır (eski değer kalmasın).
  void _syncDuplicateValues(Map<int, FPDF_PAGE> loaded, SetTextEdit edit) {
    final key = 'V'.toNativeUtf8();
    final value = toWide(edit.text);
    try {
      for (final (pageIndex, annotIndex) in edit.relatedWidgets) {
        if (pageIndex == edit.pageIndex && annotIndex == edit.annotIndex) continue;
        final page = loaded[pageIndex];
        if (page == null) continue;
        final annot = pdfium.FPDFPage_GetAnnot(page, annotIndex);
        if (annot == ffi.nullptr) continue;
        if (pdfium.FPDFAnnot_HasKey(annot, key.cast()) != 0) {
          pdfium.FPDFAnnot_SetStringValue(annot, key.cast(), value);
        }
        pdfium.FPDFPage_CloseAnnot(annot);
      }
    } finally {
      calloc.free(key);
      calloc.free(value);
    }
  }

  void _applyEdit(FPDF_FORMHANDLE form, FPDF_PAGE page, FormFieldEdit edit) {
    final annot = pdfium.FPDFPage_GetAnnot(page, edit.annotIndex);
    if (annot == ffi.nullptr) return;
    try {
      switch (edit) {
        case SetTextEdit(:final text):
          if (pdfium.FORM_SetFocusedAnnot(form, annot) == 0) return;
          pdfium.FORM_SelectAllText(form, page);
          final wide = toWide(text);
          pdfium.FORM_ReplaceSelection(form, page, wide);
          calloc.free(wide);
        case ToggleEdit(:final wantChecked):
          if ((pdfium.FPDFAnnot_IsChecked(form, annot) != 0) == wantChecked) return;
          _clickCenter(form, page, annot);
        case SelectOptionEdit(:final optionIndex):
          if (pdfium.FORM_SetFocusedAnnot(form, annot) == 0) return;
          pdfium.FORM_SetIndexSelected(form, page, optionIndex, 1);
      }
      // Odak bırakılınca değer alana işlenir ve görünüm (appearance) yeniden üretilir.
      pdfium.FORM_ForceToKillFocus(form);
    } finally {
      pdfium.FPDFPage_CloseAnnot(annot);
    }
  }

  /// Widget'ın ortasına fareyle tıklar (kutu / radyo değişimi kullanıcı tıklamasıyla aynı yoldan).
  void _clickCenter(FPDF_FORMHANDLE form, FPDF_PAGE page, FPDF_ANNOTATION annot) {
    final rect = calloc<FS_RECTF>();
    try {
      if (pdfium.FPDFAnnot_GetRect(annot, rect) == 0) return;
      final x = (rect.ref.left + rect.ref.right) / 2;
      final y = (rect.ref.top + rect.ref.bottom) / 2;
      pdfium.FORM_OnMouseMove(form, page, 0, x, y);
      pdfium.FORM_OnLButtonDown(form, page, 0, x, y);
      pdfium.FORM_OnLButtonUp(form, page, 0, x, y);
    } finally {
      calloc.free(rect);
    }
  }

  // ------------------------------------------------------------------ 3) İçe aktar

  void _importPages() {
    final baseId = job.baseId;
    final baseCount = pdfium.FPDF_GetPageCount(_d);
    // Her çıktı sayfasının belgedeki konumu; ana belgeden gelenler şimdilik orijinal sırada.
    _positions
      ..clear()
      ..addAll(List.filled(job.pages.length, -1));
    for (var i = 0; i < job.pages.length; i++) {
      final page = job.pages[i];
      if (page.sourceId != null && page.sourceId == baseId) {
        if (page.sourceIndex >= baseCount) _fail('Sayfa yok: ${page.sourceIndex}');
        _positions[i] = page.sourceIndex;
      }
    }

    // Diğer kaynaklar: ilk kullanım sırasıyla, her biri TEK çağrıda.
    final order = <String>[];
    for (final page in job.pages) {
      final id = page.sourceId;
      if (id != null && id != baseId && !order.contains(id)) order.add(id);
    }
    for (final id in order) {
      final wanted = [
        for (var i = 0; i < job.pages.length; i++)
          if (job.pages[i].sourceId == id) i,
      ];
      final source = job.sources[id];
      if (source == null) _fail('Kaynak yok: $id');
      final src = loadNativeDocument(source!);
      if (src == null) _fail('Kaynak açılamadı: ${source.path}');
      final indices = calloc<ffi.Int>(wanted.length);
      try {
        for (var k = 0; k < wanted.length; k++) {
          indices[k] = job.pages[wanted[k]].sourceIndex;
        }
        final insertAt = pdfium.FPDF_GetPageCount(_d);
        if (pdfium.FPDF_ImportPagesByIndex(_d, src!, indices, wanted.length, insertAt) == 0) {
          _fail('Sayfalar içe aktarılamadı: ${source.path}');
        }
        for (var k = 0; k < wanted.length; k++) {
          _positions[wanted[k]] = insertAt + k;
        }
      } finally {
        calloc.free(indices);
        if (src != null) pdfium.FPDF_CloseDocument(src);
      }
    }

    // Boş sayfalar (resimden PDF vb.)
    for (var i = 0; i < job.pages.length; i++) {
      final page = job.pages[i];
      if (page.sourceId != null) continue;
      final at = pdfium.FPDF_GetPageCount(_d);
      final created = pdfium.FPDFPage_New(_d, at, page.blankWidth ?? 595, page.blankHeight ?? 842);
      if (created == ffi.nullptr) _fail('Boş sayfa oluşturulamadı');
      pdfium.FPDF_ClosePage(created);
      _positions[i] = at;
    }
  }

  // ------------------------------------------------------------------ 4) Sil + sırala

  void _arrange() {
    final total = pdfium.FPDF_GetPageCount(_d);
    final used = _positions.toSet();
    if (used.length != _positions.length) _fail('Aynı sayfa iki kez kullanılamaz');

    // Kullanılmayanları sondan başa sil (sıra kaymasın).
    final unused = [
      for (var i = total - 1; i >= 0; i--)
        if (!used.contains(i)) i,
    ];
    for (final index in unused) {
      pdfium.FPDFPage_Delete(_d, index);
    }
    // Silmeden sonraki yeni konumlar.
    final removedSorted = unused.reversed.toList();
    int shift(int old) {
      var count = 0;
      for (final r in removedSorted) {
        if (r < old) {
          count++;
        } else {
          break;
        }
      }
      return old - count;
    }

    final order = [for (final p in _positions) shift(p)];
    var identity = true;
    for (var i = 0; i < order.length; i++) {
      if (order[i] != i) identity = false;
    }
    if (!identity) {
      final indices = calloc<ffi.Int>(order.length);
      try {
        for (var i = 0; i < order.length; i++) {
          indices[i] = order[i];
        }
        // Tüm sayfaları verilen sırayla en başa taşı = istenen sıra.
        if (pdfium.FPDF_MovePages(_d, indices, order.length, 0) == 0) _fail('Sayfalar sıralanamadı');
      } finally {
        calloc.free(indices);
      }
    }
    if (pdfium.FPDF_GetPageCount(_d) != job.pages.length) _fail('Sayfa sayısı tutmuyor');
  }

  void _rotate() {
    for (var i = 0; i < job.pages.length; i++) {
      final turns = job.pages[i].quarterTurns & 3;
      if (turns == 0) continue;
      final page = pdfium.FPDF_LoadPage(_d, i);
      if (page == ffi.nullptr) _fail('Sayfa yüklenemedi: $i');
      pdfium.FPDFPage_SetRotation(page, (pdfium.FPDFPage_GetRotation(page) + turns) & 3);
      pdfium.FPDF_ClosePage(page);
    }
  }

  // ------------------------------------------------------------------ 5) İçerikler

  void _writeOverlays(int pageIndex, List<ExportOp> ops) {
    (_writer ??= OverlayWriter(_d.address, job.fontBytes)).writePage(pageIndex, ops);
  }

  // ------------------------------------------------------------------ 6) Kaydet

  void _save() {
    // Font, kayıttan önce bırakılmalı değil: belge nesnesi olarak kaydedilir; yalnızca tutamaç kapatılır.
    _textPatches = _writer?.textPatches ?? const [];
    _writer?.dispose();
    _writer = null;
    if (!saveNativeDocument(_d, job.outPath)) _fail('Kaydedilemedi (PDFium hata ${pdfium.FPDF_GetLastError()})');
  }
}
