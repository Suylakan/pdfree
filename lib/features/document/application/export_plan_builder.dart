import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/pdf/export/export_plan.dart';
import '../../../core/pdf/models/form_field.dart';
import '../../../core/pdf/pdf_password.dart';
import '../../../core/pdf/models/page_overlay.dart';
import '../domain/edit_session.dart';
import '../domain/page_ref.dart';

/// Metin kutularında kullanılan font (ekranda ve PDF'te aynı).
const kTextBoxFontFamily = 'NotoSans';
const kTextBoxFontAsset = 'assets/fonts/NotoSans-Regular.ttf';

/// Bir kutu içeriğinin (metin/resim/imza) "dik" koordinatlarını sayfa koordinatına çevirir.
///
/// İçerik, eklendiği andaki sayfa dönüşüne göre ekranda dik görünecek şekilde
/// yerleştirilir; bu sınıf o dik düzlemi döndürülmemiş sayfa düzlemine eşler.
class BoxMapping {
  BoxMapping(this.rect, this.quarterTurns);

  final Rect rect;
  final int quarterTurns;

  /// İçeriğin dik hâldeki boyutu.
  Size get contentSize => quarterTurns.isOdd ? Size(rect.height, rect.width) : rect.size;

  Offset toPage(Offset c) {
    final w = rect.width;
    final h = rect.height;
    final local = switch (quarterTurns & 3) {
      0 => c,
      1 => Offset(c.dy, h - c.dx),
      2 => Offset(w - c.dx, h - c.dy),
      _ => Offset(w - c.dy, c.dx),
    };
    return rect.topLeft + local;
  }
}

/// Metin kutusu satırlarını ekrandakiyle AYNI kurallarla böler.
TextPainter layoutTextBox(TextBoxOverlay box, double maxWidth) {
  return TextPainter(
    text: TextSpan(
      text: box.text,
      style: TextStyle(fontFamily: kTextBoxFontFamily, fontSize: box.fontSize, color: Color(box.color)),
    ),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: maxWidth);
}

/// [EditSession]'ı PDFium'a gönderilecek [ExportPlan]'a çevirir.
///
/// UI isolate'inde çalışır çünkü metin satır bölme (TextPainter) ve resim çözme
/// Flutter motoruna ihtiyaç duyar; ağır PDF işi sonra arka planda yapılır.
class ExportPlanBuilder {
  ExportPlanBuilder({Future<Uint8List> Function()? loadFont}) : _loadFont = loadFont ?? _defaultFontLoader;

  final Future<Uint8List> Function() _loadFont;

  static Future<Uint8List> _defaultFontLoader() async =>
      (await rootBundle.load(kTextBoxFontAsset)).buffer.asUint8List();

  /// [pageIds] verilirse yalnızca o sayfalar (oturumdaki sırayla) dışa aktarılır.
  ///
  /// [form] verilirse oturumdaki form değerleri ana belgenin alanlarına yazılır.
  Future<ExportPlan> build(
    EditSession session, {
    Set<String>? pageIds,
    FormInfo? form,
    CompressionLevel compression = CompressionLevel.none,
  }) async {
    final selected = pageIds == null ? session.pages : session.pages.where((p) => pageIds.contains(p.id)).toList();
    final pages = <ExportPage>[];
    var needsFont = false;
    for (final page in selected) {
      final ops = <ExportOp>[];
      for (final overlay in page.overlays) {
        final op = await _toOp(session, page, overlay);
        if (op != null) ops.add(op);
        needsFont |= op is TextOp || op is InvisibleTextOp || op is ReplaceTextOp;
      }
      pages.add(
        ExportPage(sourceId: page.sourceId, sourceIndex: page.sourceIndex, quarterTurns: page.quarterTurns, ops: ops),
      );
    }
    return ExportPlan(
      pages: pages,
      fontBytes: needsFont ? await _loadFont() : null,
      // Yer imleri, form alanları ve belge bilgileri ana belgeden korunur.
      baseSourceId: session.primarySourceId,
      formEdits: form == null ? const [] : formEditsFor(form, session.formValues),
      // PDF 2.0 kuralı: SASLprep temel eşlemeleri + 127 bayt (Acrobat da böyle yapar).
      password: _outputPassword(session.password),
      compression: compression,
    );
  }

  Future<ExportOp?> _toOp(EditSession session, PageRef page, PageOverlay overlay) async {
    switch (overlay) {
      case MarkupOverlay(:final kind, :final lines, :final color):
        return MarkupOp(kind: kind, lines: lines, color: color);
      case InkOverlay(:final strokes, :final color, :final width):
        return InkOp(strokes: strokes, color: color, width: width);
      case NoteOverlay(:final text, :final color):
        return NoteOp(rect: overlay.bounds, text: text, color: color);
      case TextBoxOverlay():
        return _textOp(overlay);
      case ImageOverlay(:final assetId):
        final asset = session.images[assetId];
        return asset == null ? null : _imageOp(overlay, asset);
      case SignatureOverlay():
        return _signatureOp(overlay);
      case OcrTextOverlay(:final lines):
        return lines.isEmpty ? null : invisibleTextOp(lines);
      case TextEditOverlay(:final line, :final text):
        return line.text == text
            ? null
            : ReplaceTextOp(lines: [ReplaceLineOp(objects: line.objects, originalText: line.text, newText: text)]);
    }
  }

  TextOp _textOp(TextBoxOverlay box) {
    final map = BoxMapping(box.rect, box.quarterTurns);
    final painter = layoutTextBox(box, map.contentSize.width);
    final lines = <TextLineOp>[];
    for (final metrics in painter.computeLineMetrics()) {
      // Satırın ortasından metin aralığını bul.
      final position = painter.getPositionForOffset(Offset(metrics.left + 1, metrics.baseline - metrics.ascent / 2));
      final range = painter.getLineBoundary(position);
      final text = box.text.substring(range.start, range.end).replaceAll('\n', '');
      final origin = Offset(metrics.left, metrics.baseline);
      lines.add(
        TextLineOp(
          text: text,
          origin: map.toPage(origin),
          xAxis: map.toPage(origin + const Offset(1, 0)),
          yAxis: map.toPage(origin + const Offset(0, -1)),
        ),
      );
    }
    painter.dispose();
    return TextOp(lines: lines, fontSize: box.fontSize, color: box.color);
  }

  Future<ImageOp?> _imageOp(ImageOverlay box, ImageAsset asset) => imageOpFor(asset, box.rect, quarterTurns: box.quarterTurns);

  /// [asset] resmini sayfa uzayındaki [rect] kutusuna (dönüşüyle) yerleştiren içerik.
  /// JPEG olduğu gibi gömülür; diğer biçimler BGRA piksele çözülür. Çözülemezse `null`.
  static Future<ImageOp?> imageOpFor(ImageAsset asset, Rect rect, {int quarterTurns = 0}) async {
    final map = BoxMapping(rect, quarterTurns);
    final size = map.contentSize;
    Uint8List bytes;
    if (asset.isJpeg) {
      bytes = asset.bytes;
    } else {
      bytes = await _decodeToBgra(asset.bytes) ?? Uint8List(0);
      if (bytes.isEmpty) return null;
    }
    return ImageOp(
      // Resim birim karesi: sol-alt, sağ-alt, sol-üst köşeler
      origin: map.toPage(Offset(0, size.height)),
      xCorner: map.toPage(Offset(size.width, size.height)),
      yCorner: map.toPage(Offset.zero),
      bytes: bytes,
      isJpeg: asset.isJpeg,
      pixelWidth: asset.pixelWidth,
      pixelHeight: asset.pixelHeight,
    );
  }

  /// OCR satırlarını görünmez metin işlemine çevirir. Taban çizgisi kutunun altından
  /// yüksekliğin %20'si yukarıda (alt uzantılı harfler kutunun içinde kalsın).
  static InvisibleTextOp invisibleTextOp(List<OcrTextLine> lines) {
    final ops = <InvisibleLineOp>[];
    for (final line in lines) {
      if (line.text.trim().isEmpty || line.quad.length != 4) continue;
      final tl = line.quad[0];
      final tr = line.quad[1];
      final bl = line.quad[3];
      final along = tr - tl;
      final up = tl - bl;
      final width = along.distance;
      final height = up.distance;
      if (width < 1 || height < 1) continue;
      final ux = along / width;
      final uy = up / height;
      final origin = bl + uy * (height * 0.2);
      ops.add(
        InvisibleLineOp(
          text: line.text,
          origin: origin,
          xAxis: origin + ux,
          yAxis: origin + uy,
          width: width,
          height: height,
        ),
      );
    }
    return InvisibleTextOp(lines: ops);
  }

  PathOp _signatureOp(SignatureOverlay sig) {
    final map = BoxMapping(sig.rect, sig.quarterTurns);
    final size = map.contentSize;
    return PathOp(
      strokes: [
        for (final stroke in sig.strokes) [for (final p in stroke) map.toPage(Offset(p.dx * size.width, p.dy * size.height))],
      ],
      color: sig.color,
      width: sig.strokeWidthRatio * size.height,
    );
  }

  /// PNG vb. → BGRA ham piksel (PDFium bitmap biçimi).
  static Future<Uint8List?> _decodeToBgra(Uint8List encoded) async {
    final codec = await ui.instantiateImageCodec(encoded);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    frame.image.dispose();
    codec.dispose();
    if (data == null) return null;
    final rgba = data.buffer.asUint8List();
    for (var i = 0; i < rgba.length; i += 4) {
      final r = rgba[i];
      rgba[i] = rgba[i + 2];
      rgba[i + 2] = r;
    }
    return rgba;
  }
}

/// Oturum şifresinden çıktı şifresi. Normalize edilince boş kalırsa (yalnızca görünmez
/// karakterler) ham şifre kesilerek kullanılır; şifre asla sessizce düşmez.
String? _outputPassword(String? password) {
  if (password == null || password.isEmpty) return null;
  final normalized = normalizePdfPassword(password);
  if (normalized.isNotEmpty) return normalized;
  return String.fromCharCodes(password.runes.take(kMaxPdfPasswordBytes ~/ 4));
}

final exportPlanBuilderProvider = Provider<ExportPlanBuilder>((ref) => ExportPlanBuilder());
