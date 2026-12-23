import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:math' as math;
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:pdfium_flutter/pdfium_flutter.dart';
import 'package:pdfrx/pdfrx.dart' show BackgroundWorkerTask;

import '../models/glyph_directions.dart';
import '../text_lines.dart';
import 'native_util.dart';

/// Bir metin nesnesinin karakterleri. [gaps]: PDFium'un, nesnenin İÇİNDEKİ geniş aralıklar
/// (TJ kerning'i) için eklediği boşlukların dizinleri; bunların kodu yoktur.
typedef ObjectText = ({List<int> runes, Set<int> gaps});

/// Metin nesnesi (adres) → karakterleri.
///
/// PDFium çıkarılan metne kendi boşluklarını ve satır sonlarını ekler. Nesneler arasındakiler
/// (yerleşime ve sayfanın dönüşüne göre değişir) alınmaz; nesnenin içindekiler kelime
/// ayırıcıdır, tutulur. Satır sonundaki kısa çizginin yerine konan özel kod geri çevrilir.
Map<int, ObjectText> readObjectTexts(FPDF_TEXTPAGE textPage) {
  final p = pdfium;
  final result = <int, ObjectText>{};
  final count = p.FPDFText_CountChars(textPage);
  var previous = 0;
  var pendingGap = false;
  for (var i = 0; i < count; i++) {
    if (p.FPDFText_IsGenerated(textPage, i) == 1) {
      pendingGap = true;
      continue;
    }
    final obj = p.FPDFText_GetTextObject(textPage, i);
    if (obj == ffi.nullptr) continue;
    final code = p.FPDFText_IsHyphen(textPage, i) == 1 ? 0x2D : p.FPDFText_GetUnicode(textPage, i);
    if (code <= 0 || code > 0x10FFFF) continue;
    final entry = result[obj.address] ??= (runes: <int>[], gaps: <int>{});
    if (pendingGap && previous == obj.address) {
      entry.gaps.add(entry.runes.length);
      entry.runes.add(0x20);
    }
    entry.runes.add(code);
    previous = obj.address;
    pendingGap = false;
  }
  return result;
}

/// Sayfanın üst düzey metin nesnelerini okur (form XObject içindekiler hariç).
///
/// YALNIZCA PDFium worker isolate'inde. [left] / [top]: sayfa sınır kutusu (PDF uzayı →
/// sol-üst orijinli sayfa uzayı dönüşümü için).
List<PdfTextObject> readPageTextObjects(FPDF_PAGE page, {required double left, required double top}) {
  final p = pdfium;
  final result = <PdfTextObject>[];
  final textPage = p.FPDFText_LoadPage(page);
  final matrix = calloc<FS_MATRIX>();
  final size = calloc<ffi.Float>();
  final box = calloc<ffi.Float>(4);
  final rgba = calloc<ffi.UnsignedInt>(4);
  final angle = calloc<ffi.Int>();
  final texts = textPage == ffi.nullptr ? const <int, ObjectText>{} : readObjectTexts(textPage);
  final fonts = <int, ({String name, bool bold, bool italic})>{};
  try {
    final count = p.FPDFPage_CountObjects(page);
    for (var i = 0; i < count; i++) {
      final obj = p.FPDFPage_GetObject(page, i);
      if (obj == ffi.nullptr || p.FPDFPageObj_GetType(obj) != FPDF_PAGEOBJ_TEXT) continue;
      if (p.FPDFPageObj_GetMatrix(obj, matrix) == 0) continue;
      if (p.FPDFPageObj_GetBounds(obj, box, box + 1, box + 2, box + 3) == 0) continue;
      if (p.FPDFTextObj_GetFontSize(obj, size) == 0) continue;
      final m = matrix.ref;
      final axis = math.sqrt(m.a * m.a + m.b * m.b);
      final upScale = math.sqrt(m.c * m.c + m.d * m.d);
      if (axis < 1e-6 || upScale < 1e-6) continue;
      final text = String.fromCharCodes(texts[obj.address]?.runes ?? const []);
      final font = p.FPDFTextObj_GetFont(obj);
      final info = fonts[font.address] ??= _fontInfo(font, angle);
      p.FPDFPageObj_GetFillColor(obj, rgba, rgba + 1, rgba + 2, rgba + 3);
      result.add(
        PdfTextObject(
          index: i,
          text: text,
          // PDF (sol-alt) → sayfa uzayı (sol-üst)
          bounds: Rect.fromLTRB(box[0] - left, top - box[3], box[2] - left, top - box[1]),
          origin: Offset(m.e - left, top - m.f),
          direction: Offset(m.a / axis, -m.b / axis),
          fontSize: size.value * upScale,
          fontKey: font.address,
          fontName: info.name,
          color: (rgba[3] << 24) | (rgba[0] << 16) | (rgba[1] << 8) | rgba[2],
          renderMode: p.FPDFTextObj_GetTextRenderMode(obj).value,
          bold: info.bold,
          italic: info.italic,
        ),
      );
    }
  } finally {
    if (textPage != ffi.nullptr) p.FPDFText_ClosePage(textPage);
    calloc.free(matrix);
    calloc.free(size);
    calloc.free(box);
    calloc.free(rgba);
    calloc.free(angle);
  }
  return result;
}

({String name, bool bold, bool italic}) _fontInfo(FPDF_FONT font, ffi.Pointer<ffi.Int> angle) {
  if (font == ffi.nullptr) return (name: '', bold: false, italic: false);
  var name = '';
  final needed = pdfium.FPDFFont_GetBaseFontName(font, ffi.nullptr, 0);
  if (needed > 1) {
    final buffer = calloc<ffi.Char>(needed);
    pdfium.FPDFFont_GetBaseFontName(font, buffer, needed);
    name = latin1.decode(buffer.cast<ffi.Uint8>().asTypedList(needed - 1), allowInvalid: true);
    calloc.free(buffer);
  }
  // Alt küme öneki ("ABCDEF+Arial-Bold") atılır.
  final plus = name.indexOf('+');
  if (plus == 6) name = name.substring(7);
  final lower = name.toLowerCase();
  final weight = pdfium.FPDFFont_GetWeight(font);
  final bold = weight >= 600 || lower.contains('bold') || lower.contains('black') || lower.contains('heavy');
  final italic = (pdfium.FPDFFont_GetItalicAngle(font, angle) != 0 && angle.value != 0) ||
      lower.contains('italic') ||
      lower.contains('oblique');
  return (name: name, bold: bold, italic: italic);
}

/// Boşluk olmayan karakterlerin okuma yönleri, PDFium'un metin sırasıyla.
GlyphDirections _readGlyphDirections(FPDF_PAGE page) {
  final p = pdfium;
  final textPage = p.FPDFText_LoadPage(page);
  if (textPage == ffi.nullptr) return GlyphDirections.none;
  final origin = calloc<ffi.Double>(2);
  final actualTextKey = 'ActualText'.toNativeUtf8();
  try {
    final space = RegExp(r'\s');
    final count = p.FPDFText_CountChars(textPage);
    final turns = <int>[];
    final fonts = <int>[]; // karakterin fontu (adres; 0: bilinmiyor)
    final verticalFonts = <int>{};
    final runs = <({int start, int end})>[];
    var object = 0, font = 0;
    int? runStart; // nesnenin metni /ActualText'ten geliyorsa ilk karakteri
    Offset? previous; // aynı nesnedeki önceki karakterin yazım noktası
    void closeRun() {
      if (runStart case final start?) runs.add((start: start, end: turns.length));
      runStart = null;
    }

    for (var i = 0; i < count; i++) {
      final char = String.fromCharCode(p.FPDFText_GetUnicode(textPage, i));
      if (space.hasMatch(char)) continue;
      final angle = p.FPDFText_GetCharAngle(textPage, i); // radyan; hata: -1
      final quarter = angle < 0 ? 0 : (angle / (math.pi / 2)).round() % 4;

      final obj = p.FPDFText_GetTextObject(textPage, i);
      if (obj.address != object) {
        closeRun();
        object = obj.address;
        previous = null;
        font = obj == ffi.nullptr ? 0 : p.FPDFTextObj_GetFont(obj).address;
        if (obj != ffi.nullptr && _hasActualText(obj, actualTextKey.cast())) runStart = turns.length;
      }
      if (font != 0 && p.FPDFText_GetCharOrigin(textPage, i, origin, origin + 1) != 0) {
        final now = Offset(origin[0], origin[1]);
        if (previous != null && _advancesDownwards(now - previous, quarter)) verticalFonts.add(font);
        previous = now;
      }
      for (var unit = 0; unit < char.length; unit++) {
        turns.add(quarter);
        fonts.add(font);
      }
    }
    closeRun();
    // Dikey yazım (Japonca / Çince sütun) fontun özelliğidir: harfler dik durur, satır aşağı akar.
    if (verticalFonts.isNotEmpty) {
      for (var i = 0; i < turns.length; i++) {
        if (verticalFonts.contains(fonts[i])) turns[i] = (turns[i] + 1) % 4;
      }
    }
    return GlyphDirections(turns, actualTextRuns: runs);
  } finally {
    calloc
      ..free(origin)
      ..free(actualTextKey);
    p.FPDFText_ClosePage(textPage);
  }
}

/// [quarter] yönünde duran bir harften sonraki harf, satır boyunca değil harfin ALTINA mı
/// yazılmış? [step]: iki yazım noktasının farkı (PDF uzayı, y yukarı).
bool _advancesDownwards(Offset step, int quarter) {
  final (along, down) = switch (quarter) {
    1 => (-step.dy, -step.dx),
    2 => (-step.dx, step.dy),
    3 => (step.dy, step.dx),
    _ => (step.dx, -step.dy),
  };
  return down > 0.01 && down > 2 * along.abs();
}

/// Nesne, metni `/ActualText` ile verilen işaretli içeriğin parçası mı?
bool _hasActualText(FPDF_PAGEOBJECT obj, FPDF_BYTESTRING key) {
  final p = pdfium;
  for (var i = p.FPDFPageObj_CountMarks(obj) - 1; i >= 0; i--) {
    final mark = p.FPDFPageObj_GetMark(obj, i);
    if (mark != ffi.nullptr && p.FPDFPageObjMark_GetParamValueType(mark, key) == FPDF_OBJECT_STRING) return true;
  }
  return false;
}

/// `computeCooperativeTask` fabrikası: bir sayfanın metin nesneleri.
BackgroundWorkerTask<List<PdfTextObject>> createTextObjectsReadTask((NativeSource, int) args, int? _) =>
    _PageReadTask(args.$1, args.$2, const [], (page) {
      final box = calloc<FS_RECTF>();
      try {
        pdfium.FPDF_GetPageBoundingBox(page, box);
        return readPageTextObjects(page, left: box.ref.left, top: box.ref.top);
      } finally {
        calloc.free(box);
      }
    });

/// `computeCooperativeTask` fabrikası: AÇIK belgenin bir sayfasındaki karakterlerin yönleri.
/// (Dosya bu arada taşınmış ya da silinmiş olabilir; diskten okunmaz.)
BackgroundWorkerTask<GlyphDirections> createGlyphDirectionsReadTask(int pageIndex, int? document) =>
    _PageReadTask(null, pageIndex, GlyphDirections.none, _readGlyphDirections, openDocument: document);

/// Bir sayfayı okur: [openDocument] verilmişse açık belgeden (tutamaç ödünçtür, kapatılmaz),
/// yoksa [source] diskten açılarak. Sayfa açılamazsa sonuç başlangıç değeridir.
class _PageReadTask<T> extends BackgroundWorkerTask<T> {
  _PageReadTask(this.source, this.pageIndex, this._result, this.read, {this.openDocument});

  final NativeSource? source;
  final int? openDocument;
  final int pageIndex;
  final T Function(FPDF_PAGE page) read;
  T _result;

  @override
  T get result => _result;

  @override
  bool run() {
    if (openDocument case final address?) {
      _readPage(FPDF_DOCUMENT.fromAddress(address));
    } else if (source case final source?) {
      final doc = loadNativeDocument(source);
      if (doc == null) return true;
      try {
        _readPage(doc);
      } finally {
        pdfium.FPDF_CloseDocument(doc);
      }
    }
    return true;
  }

  void _readPage(FPDF_DOCUMENT doc) {
    final page = pdfium.FPDF_LoadPage(doc, pageIndex);
    if (page == ffi.nullptr) return;
    try {
      _result = read(page);
    } finally {
      pdfium.FPDF_ClosePage(page);
    }
  }

  @override
  void dispose() {}
}
