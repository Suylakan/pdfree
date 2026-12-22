import 'dart:ffi' as ffi;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:pdfium_flutter/pdfium_flutter.dart';

import '../export/export_plan.dart';
import '../font_coverage.dart';
import '../font_rename.dart';
import '../postprocess/pdf_text_patch.dart';
import 'text_replace_native.dart';

/// İşaretleme / metin / resim / imza içeriklerini bir PDFium belgesinin sayfalarına yazar.
///
/// YALNIZCA PDFium worker isolate'inde (bir `BackgroundWorkerTask` adımı içinde)
/// kullanılır; belge tutamacı ödünç alınır, kapatılmaz.
class OverlayWriter {
  OverlayWriter(this._docAddress, this.fontBytes);

  final int _docAddress;
  final Uint8List? fontBytes;
  FPDF_FONT? _font;
  late final FontCoverage _coverage = fontBytes == null ? FontCoverage.unknown : FontCoverage.parse(fontBytes!);

  /// Son işlemde içerik akışına uygulanacak özgün metin düzenlemeleri.
  final List<PageTextPatch> textPatches = [];

  PDFium get _p => pdfiumBindings;
  FPDF_DOCUMENT get _doc => FPDF_DOCUMENT.fromAddress(_docAddress);

  /// Yüklenen fontu bırakır (belge kapanmadan önce çağrılmalı).
  void dispose() {
    final font = _font;
    if (font != null && font != ffi.nullptr) _p.FPDFFont_Close(font);
    _font = null;
  }

  /// [pageIndex] (0 tabanlı) sayfasına [ops] içeriklerini yazar.
  void writePage(int pageIndex, List<ExportOp> ops) => _writePage(pageIndex, ops);

  void _writePage(int pageIndex, List<ExportOp> ops) {
    final page = _p.FPDF_LoadPage(_doc, pageIndex);
    if (page == ffi.nullptr) return;
    final box = calloc<FS_RECTF>();
    try {
      _p.FPDF_GetPageBoundingBox(page, box);
      // Sayfa uzayı (sol-üst orijin) → PDF kullanıcı uzayı (sol-alt orijin, CropBox ofsetli)
      final left = box.ref.left;
      final top = box.ref.top;
      Offset toPdf(Offset p) => Offset(left + p.dx, top - p.dy);

      var contentChanged = false;
      // Önce açıklamalar, sonra sayfa nesneleri: açıklama oluşturmak, henüz içerik
      // akışına yazılmamış nesneleri geçersiz kılabildiği için sıra önemli.
      for (final op in ops.whereType<MarkupOp>()) {
        _addMarkup(page, op, toPdf);
      }
      for (final op in ops.whereType<InkOp>()) {
        _addInk(page, op, toPdf);
      }
      for (final op in ops.whereType<NoteOp>()) {
        _addNote(page, op, toPdf);
      }
      // Özgün metin düzenlemeleri, yeni nesneler eklenmeden önce (nesne dizinleri bozulmasın).
      // Özgün nesneler değiştirilmez: yalnızca yeni metin eklenir, kalanı son işlemde.
      final edits = [for (final op in ops.whereType<ReplaceTextOp>()) ...op.lines];
      if (edits.isNotEmpty) {
        final patch = TextReplacer(_doc, _loadFont).prepare(page, pageIndex, edits, left: left, top: top);
        if (patch != null) {
          textPatches.add(patch);
          contentChanged |= patch.edits.any((e) => e.any((l) => l.pieces.isNotEmpty));
        }
      }
      final ordered = ops.where((o) => o is TextOp || o is ImageOp || o is PathOp || o is InvisibleTextOp);
      for (final op in ordered) {
        switch (op) {
          case MarkupOp() || InkOp() || NoteOp() || ReplaceTextOp():
            break; // yukarıda yazıldı
          case TextOp():
            contentChanged |= _addText(page, op, toPdf);
          case ImageOp():
            contentChanged |= _addImage(page, op, toPdf);
          case PathOp():
            contentChanged |= _addPaths(page, op, toPdf);
          case InvisibleTextOp():
            contentChanged |= _addInvisibleText(page, op, toPdf);
        }
      }
      // Sayfa nesneleri eklendiyse içerik akışını yeniden üret.
      if (contentChanged) _p.FPDFPage_GenerateContent(page);
    } finally {
      calloc.free(box);
      _p.FPDF_ClosePage(page);
    }
  }

  // -------------------------------------------------------------- Açıklamalar (annotation)

  void _setColor(FPDF_ANNOTATION annot, int argb, {int? alpha}) {
    _p.FPDFAnnot_SetColor(
      annot,
      FPDFANNOT_COLORTYPE.FPDFANNOT_COLORTYPE_Color,
      (argb >> 16) & 0xFF,
      (argb >> 8) & 0xFF,
      argb & 0xFF,
      alpha ?? (argb >> 24) & 0xFF,
    );
  }

  void _setRect(FPDF_ANNOTATION annot, Rect pdfRect) {
    final r = calloc<FS_RECTF>();
    r.ref
      ..left = pdfRect.left
      ..right = pdfRect.right
      // PDF'te top > bottom
      ..top = math.max(pdfRect.top, pdfRect.bottom)
      ..bottom = math.min(pdfRect.top, pdfRect.bottom);
    _p.FPDFAnnot_SetRect(annot, r);
    calloc.free(r);
  }

  Rect _pdfRectOf(Rect pageRect, Offset Function(Offset) toPdf) =>
      Rect.fromPoints(toPdf(pageRect.topLeft), toPdf(pageRect.bottomRight));

  void _addMarkup(FPDF_PAGE page, MarkupOp op, Offset Function(Offset) toPdf) {
    if (op.lines.isEmpty) return;
    final subtype = switch (op.kind) {
      MarkupKind.highlight => FPDF_ANNOT_HIGHLIGHT,
      MarkupKind.underline => FPDF_ANNOT_UNDERLINE,
      MarkupKind.strikeout => FPDF_ANNOT_STRIKEOUT,
    };
    final annot = _p.FPDFPage_CreateAnnot(page, subtype);
    if (annot == ffi.nullptr) return;
    try {
      // Vurgulama görünümü "çarpma" karışımıyla çizilir; tam opak renk kullanılır.
      _setColor(annot, op.color, alpha: 255);
      final quad = calloc<FS_QUADPOINTSF>();
      var bounds = _pdfRectOf(op.lines.first.rect, toPdf);
      for (final line in op.lines) {
        final [tl, tr, br, bl] = [for (final c in line.corners) toPdf(c)];
        // Sıra, METNİN yönüne göre: sol-üst, sağ-üst, sol-alt, sağ-alt (Acrobat ile uyumlu;
        // görüntüleyiciler çizgiyi 3. ve 4. köşe arasına koyar).
        quad.ref
          ..x1 = tl.dx
          ..y1 = tl.dy
          ..x2 = tr.dx
          ..y2 = tr.dy
          ..x3 = bl.dx
          ..y3 = bl.dy
          ..x4 = br.dx
          ..y4 = br.dy;
        _p.FPDFAnnot_AppendAttachmentPoints(annot, quad);
        bounds = bounds.expandToInclude(_pdfRectOf(line.rect, toPdf));
      }
      calloc.free(quad);
      _setRect(annot, bounds);
      if (op.kind != MarkupKind.highlight) _setStrokeAppearance(annot, op, toPdf);
      _p.FPDFAnnot_SetFlags(annot, FPDF_ANNOT_FLAG_PRINT);
    } finally {
      _p.FPDFPage_CloseAnnot(annot);
    }
  }

  /// Altı / üstü çizgilerinin görünümü (/AP). Yazılmazsa PDFium tabanlı görüntüleyiciler
  /// köşe sırasına bakmadan çizgiyi hep kutunun alt kenarına YATAY koyar; dikey yazılmış
  /// metinde yanlış yerde kalır. Dikdörtgen (/Rect = /BBox) önceden ayarlanmış olmalı.
  void _setStrokeAppearance(FPDF_ANNOTATION annot, MarkupOp op, Offset Function(Offset) toPdf) {
    String n(double v) => v.toStringAsFixed(3);
    String c(int shift) => n(((op.color >> shift) & 0xFF) / 255);
    final content = StringBuffer('q ${c(16)} ${c(8)} ${c(0)} RG');
    for (final line in op.lines) {
      final (from, to) = line.strokeFor(op.kind);
      final (a, b) = (toPdf(from), toPdf(to));
      content.write(' ${n(line.strokeWidth)} w ${n(a.dx)} ${n(a.dy)} m ${n(b.dx)} ${n(b.dy)} l S');
    }
    content.write(' Q');
    final value = _wide(content.toString());
    _p.FPDFAnnot_SetAP(annot, FPDF_ANNOT_APPEARANCEMODE_NORMAL, value);
    calloc.free(value);
  }

  void _addInk(FPDF_PAGE page, InkOp op, Offset Function(Offset) toPdf) {
    final annot = _p.FPDFPage_CreateAnnot(page, FPDF_ANNOT_INK);
    if (annot == ffi.nullptr) return;
    try {
      _setColor(annot, op.color);
      _p.FPDFAnnot_SetBorder(annot, 0, 0, op.width);
      Rect? bounds;
      for (final stroke in op.strokes) {
        if (stroke.isEmpty) continue;
        final points = calloc<FS_POINTF>(stroke.length);
        for (var i = 0; i < stroke.length; i++) {
          final p = toPdf(stroke[i]);
          points[i]
            ..x = p.dx
            ..y = p.dy;
          final r = Rect.fromCircle(center: p, radius: op.width);
          bounds = bounds?.expandToInclude(r) ?? r;
        }
        _p.FPDFAnnot_AddInkStroke(annot, points, stroke.length);
        calloc.free(points);
      }
      if (bounds != null) _setRect(annot, bounds);
      _p.FPDFAnnot_SetFlags(annot, FPDF_ANNOT_FLAG_PRINT);
    } finally {
      _p.FPDFPage_CloseAnnot(annot);
    }
  }

  void _addNote(FPDF_PAGE page, NoteOp op, Offset Function(Offset) toPdf) {
    final annot = _p.FPDFPage_CreateAnnot(page, FPDF_ANNOT_TEXT);
    if (annot == ffi.nullptr) return;
    try {
      _setColor(annot, op.color, alpha: 255);
      _setRect(annot, _pdfRectOf(op.rect, toPdf));
      _setString(annot, 'Contents', op.text);
      _p.FPDFAnnot_SetFlags(annot, FPDF_ANNOT_FLAG_PRINT);
    } finally {
      _p.FPDFPage_CloseAnnot(annot);
    }
  }

  void _setString(FPDF_ANNOTATION annot, String key, String value) {
    final k = key.toNativeUtf8();
    final v = _wide(value);
    _p.FPDFAnnot_SetStringValue(annot, k.cast(), v);
    calloc.free(k);
    calloc.free(v);
  }

  /// UTF-16LE, sıfır sonlu dize (FPDF_WIDESTRING).
  ffi.Pointer<FPDF_WCHAR> _wide(String s) {
    final units = s.codeUnits;
    final ptr = calloc<FPDF_WCHAR>(units.length + 1);
    for (var i = 0; i < units.length; i++) {
      ptr[i] = units[i];
    }
    ptr[units.length] = 0;
    return ptr;
  }

  // -------------------------------------------------------------- Sayfa nesneleri (kalıcı)

  FPDF_FONT? _loadFont() {
    if (_font != null) return _font;
    // Benzersiz PostScript adı: belgedeki aynı adlı (alt küme) fontla karışmasın.
    final bytes = fontBytes == null ? null : renamePostScriptName(fontBytes!, kEmbeddedFontName);
    if (bytes != null) {
      final data = calloc<ffi.Uint8>(bytes.length);
      data.asTypedList(bytes.length).setAll(0, bytes);
      // cid=1: Unicode (Türkçe ğ, ş, ı, İ dahil) karakterler için CID font
      _font = _p.FPDFText_LoadFont(_doc, data, bytes.length, FPDF_FONT_TRUETYPE, 1);
      calloc.free(data); // PDFium veriyi kopyalar
    }
    if (_font == null || _font == ffi.nullptr) {
      final name = 'Helvetica'.toNativeUtf8();
      _font = _p.FPDFText_LoadStandardFont(_doc, name.cast());
      calloc.free(name);
    }
    return _font;
  }

  bool _addText(FPDF_PAGE page, TextOp op, Offset Function(Offset) toPdf) {
    final font = _loadFont();
    if (font == null || font == ffi.nullptr) return false;
    var added = false;
    for (final line in op.lines) {
      if (line.text.trim().isEmpty) continue;
      final obj = _p.FPDFPageObj_CreateTextObj(_doc, font, op.fontSize);
      if (obj == ffi.nullptr) continue;
      final text = _wide(line.text);
      _p.FPDFText_SetText(obj, text);
      calloc.free(text);
      _setFill(obj, op.color);
      final o = toPdf(line.origin);
      final x = toPdf(line.xAxis) - o;
      final y = toPdf(line.yAxis) - o;
      _p.FPDFPageObj_Transform(obj, x.dx, x.dy, y.dx, y.dy, o.dx, o.dy);
      added |= _p.FPDFPage_InsertObject(page, obj) != 0;
    }
    return added;
  }

  /// OCR satırları: görünmez metin (render modu 3), her satır taranmış görüntüdeki
  /// genişliğine yatayda ölçeklenir; seçim / arama vurgusu doğru yere düşer.
  bool _addInvisibleText(FPDF_PAGE page, InvisibleTextOp op, Offset Function(Offset) toPdf) {
    final font = _loadFont();
    if (font == null || font == ffi.nullptr) return false;
    final bounds = calloc<ffi.Float>(4);
    var added = false;
    try {
      for (final line in op.lines) {
        final size = line.height * 0.8;
        final obj = _p.FPDFPageObj_CreateTextObj(_doc, font, size);
        if (obj == ffi.nullptr) continue;
        // Gömülü fontta olmayan karakterler (→, ≥, ✓…) boşluk olarak yazılır, satırın gerçek
        // metni /ActualText ile verilir: arama ve kopyalama onu kullanır.
        final complete = line.text.runes.every(_coverage.has);
        final text = _wide(
          complete ? line.text : String.fromCharCodes([for (final r in line.text.runes) _coverage.has(r) ? r : 0x20]),
        );
        _p.FPDFText_SetText(obj, text);
        calloc.free(text);
        if (!complete) _setActualText(obj, line.text);
        _p.FPDFTextObj_SetTextRenderMode(obj, FPDF_TEXT_RENDERMODE.FPDF_TEXTRENDERMODE_INVISIBLE);
        // Doğal genişlik (dönüşümsüz): satır genişliğine sığdırmak için ölçek.
        var scaleX = 1.0;
        if (_p.FPDFPageObj_GetBounds(obj, bounds, bounds + 1, bounds + 2, bounds + 3) != 0) {
          final natural = bounds[2] - bounds[0];
          if (natural > 0.1) scaleX = line.width / natural;
        }
        final o = toPdf(line.origin);
        final x = toPdf(line.xAxis) - o;
        final y = toPdf(line.yAxis) - o;
        _p.FPDFPageObj_Transform(obj, x.dx * scaleX, x.dy * scaleX, y.dx, y.dy, o.dx, o.dy);
        added |= _p.FPDFPage_InsertObject(page, obj) != 0;
      }
    } finally {
      calloc.free(bounds);
    }
    return added;
  }

  /// Nesneyi `/Span <</ActualText …>> BDC … EMC` içine alır (UTF-16BE, BOM'lu).
  void _setActualText(FPDF_PAGEOBJECT obj, String text) {
    final name = 'Span'.toNativeUtf8();
    final key = 'ActualText'.toNativeUtf8();
    final units = text.codeUnits;
    final bytes = calloc<ffi.UnsignedChar>(2 + units.length * 2);
    bytes[0] = 0xFE;
    bytes[1] = 0xFF;
    for (final (i, unit) in units.indexed) {
      bytes[2 + i * 2] = unit >> 8;
      bytes[3 + i * 2] = unit & 0xFF;
    }
    final mark = _p.FPDFPageObj_AddMark(obj, name.cast());
    if (mark != ffi.nullptr) {
      _p.FPDFPageObjMark_SetBlobParam(_doc, obj, mark, key.cast(), bytes, 2 + units.length * 2);
    }
    calloc
      ..free(name)
      ..free(key)
      ..free(bytes);
  }

  void _setFill(FPDF_PAGEOBJECT obj, int argb) => _p.FPDFPageObj_SetFillColor(
    obj,
    (argb >> 16) & 0xFF,
    (argb >> 8) & 0xFF,
    argb & 0xFF,
    (argb >> 24) & 0xFF,
  );

  bool _addImage(FPDF_PAGE page, ImageOp op, Offset Function(Offset) toPdf) {
    final img = _p.FPDFPageObj_NewImageObj(_doc);
    if (img == ffi.nullptr) return false;
    final pages = calloc<FPDF_PAGE>(1);
    pages[0] = page;
    try {
      final ok = op.isJpeg ? _loadJpeg(pages, img, op.bytes) : _loadBitmap(pages, img, op);
      if (!ok) {
        _p.FPDFPageObj_Destroy(img);
        return false;
      }
      final o = toPdf(op.origin);
      final x = toPdf(op.xCorner) - o;
      final y = toPdf(op.yCorner) - o;
      _p.FPDFImageObj_SetMatrix(img, x.dx, x.dy, y.dx, y.dy, o.dx, o.dy);
      return _p.FPDFPage_InsertObject(page, img) != 0;
    } finally {
      calloc.free(pages);
    }
  }

  bool _loadBitmap(ffi.Pointer<FPDF_PAGE> pages, FPDF_PAGEOBJECT img, ImageOp op) {
    final bitmap = _p.FPDFBitmap_CreateEx(op.pixelWidth, op.pixelHeight, FPDFBitmap_BGRA, ffi.nullptr, 0);
    if (bitmap == ffi.nullptr) return false;
    try {
      final stride = _p.FPDFBitmap_GetStride(bitmap);
      final buffer = _p.FPDFBitmap_GetBuffer(bitmap).cast<ffi.Uint8>().asTypedList(stride * op.pixelHeight);
      final rowBytes = op.pixelWidth * 4;
      for (var y = 0; y < op.pixelHeight; y++) {
        buffer.setRange(y * stride, y * stride + rowBytes, op.bytes, y * rowBytes);
      }
      return _p.FPDFImageObj_SetBitmap(pages, 1, img, bitmap) != 0;
    } finally {
      _p.FPDFBitmap_Destroy(bitmap);
    }
  }

  /// JPEG'i yeniden sıkıştırmadan, olduğu gibi gömer (fotoğraflarda kalite + küçük dosya).
  bool _loadJpeg(ffi.Pointer<FPDF_PAGE> pages, FPDF_PAGEOBJECT img, Uint8List bytes) {
    final data = calloc<ffi.Uint8>(bytes.length);
    data.asTypedList(bytes.length).setAll(0, bytes);
    _jpegSource = data;
    _jpegLength = bytes.length;
    final callback = ffi.NativeCallable<_GetBlockNative>.isolateLocal(_getBlock, exceptionalReturn: 0);
    final access = calloc<FPDF_FILEACCESS>();
    try {
      access.ref
        ..m_FileLen = bytes.length
        ..m_GetBlock = callback.nativeFunction
        ..m_Param = ffi.nullptr;
      // "Inline": veri bu çağrı sırasında okunur; geri çağırım senkron çalışır.
      return _p.FPDFImageObj_LoadJpegFileInline(pages, 1, img, access) != 0;
    } finally {
      callback.close();
      calloc.free(access);
      calloc.free(data);
      _jpegSource = null;
    }
  }

  bool _addPaths(FPDF_PAGE page, PathOp op, Offset Function(Offset) toPdf) {
    var added = false;
    for (final stroke in op.strokes) {
      if (stroke.isEmpty) continue;
      final first = toPdf(stroke.first);
      final path = _p.FPDFPageObj_CreateNewPath(first.dx, first.dy);
      if (path == ffi.nullptr) continue;
      if (stroke.length == 1) {
        // Tek nokta: görünür olması için çok kısa bir çizgi
        _p.FPDFPath_LineTo(path, first.dx + 0.01, first.dy);
      } else {
        for (final point in stroke.skip(1)) {
          final p = toPdf(point);
          _p.FPDFPath_LineTo(path, p.dx, p.dy);
        }
      }
      _p.FPDFPageObj_SetStrokeColor(
        path,
        (op.color >> 16) & 0xFF,
        (op.color >> 8) & 0xFF,
        op.color & 0xFF,
        (op.color >> 24) & 0xFF,
      );
      _p.FPDFPageObj_SetStrokeWidth(path, op.width);
      _p.FPDFPageObj_SetLineCap(path, FPDF_LINECAP_ROUND);
      _p.FPDFPageObj_SetLineJoin(path, FPDF_LINEJOIN_ROUND);
      _p.FPDFPath_SetDrawMode(path, FPDF_FILLMODE_NONE, 1);
      added |= _p.FPDFPage_InsertObject(page, path) != 0;
    }
    return added;
  }
}

// JPEG okuma geri çağırımı için worker isolate'indeki geçici durum.
ffi.Pointer<ffi.Uint8>? _jpegSource;
int _jpegLength = 0;

typedef _GetBlockNative =
    ffi.Int Function(ffi.Pointer<ffi.Void>, ffi.UnsignedLong, ffi.Pointer<ffi.UnsignedChar>, ffi.UnsignedLong);

int _getBlock(ffi.Pointer<ffi.Void> param, int position, ffi.Pointer<ffi.UnsignedChar> buffer, int size) {
  final source = _jpegSource;
  if (source == null || position < 0 || position + size > _jpegLength) return 0;
  buffer.cast<ffi.Uint8>().asTypedList(size).setAll(0, source.asTypedList(_jpegLength).sublist(position, position + size));
  return 1;
}
