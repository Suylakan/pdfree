import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:math' as math;
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:pdfium_flutter/pdfium_flutter.dart';
import 'package:pdfrx/pdfrx.dart' show BackgroundWorkerTask;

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

/// `computeCooperativeTask` fabrikası: bir sayfanın metin nesneleri.
BackgroundWorkerTask<List<PdfTextObject>> createTextObjectsReadTask((NativeSource, int) args, int? _) =>
    TextObjectsReadTask(args.$1, args.$2);

/// Kaynak belgenin bir sayfasındaki metin nesnelerini okur (belge diskten bağımsız açılır).
class TextObjectsReadTask extends BackgroundWorkerTask<List<PdfTextObject>> {
  TextObjectsReadTask(this.source, this.pageIndex);

  final NativeSource source;
  final int pageIndex;
  List<PdfTextObject> _result = const [];

  @override
  List<PdfTextObject> get result => _result;

  @override
  bool run() {
    final doc = loadNativeDocument(source);
    if (doc == null) return true;
    try {
      final page = pdfium.FPDF_LoadPage(doc, pageIndex);
      if (page == ffi.nullptr) return true;
      final box = calloc<FS_RECTF>();
      try {
        pdfium.FPDF_GetPageBoundingBox(page, box);
        _result = readPageTextObjects(page, left: box.ref.left, top: box.ref.top);
      } finally {
        calloc.free(box);
        pdfium.FPDF_ClosePage(page);
      }
    } finally {
      pdfium.FPDF_CloseDocument(doc);
    }
    return true;
  }

  @override
  void dispose() {}
}
