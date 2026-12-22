import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../core/pdf/models/page_geometry.dart';
import '../../../core/pdf/models/page_overlay.dart';
import '../../document/application/export_plan_builder.dart';
import 'overlay_image_cache.dart';

/// Bir sayfadaki tüm içerikleri (ve sürmekte olan çizimi) tek geçişte çizer.
///
/// Çizim, PDF'e yazılacak olanla aynı geometriyi kullanır (WYSIWYG).
class OverlayPainter extends CustomPainter {
  OverlayPainter({
    required this.overlays,
    required this.geometry,
    required this.images,
    required this.imageCache,
    this.draft,
    this.selectedId,
    this.selectionColor,
  }) : super(repaint: imageCache);

  final List<PageOverlay> overlays;
  final PageGeometry geometry;
  final Map<String, ImageAsset> images;
  final OverlayImageCache imageCache;

  /// Henüz eklenmemiş, çizilmekte olan içerik (önizleme).
  final PageOverlay? draft;
  final String? selectedId;
  final Color? selectionColor;

  @override
  void paint(Canvas canvas, Size size) {
    // Metin düzenlemeleri önce: örtüleri, aynı satıra eklenmiş vurguyu ya da resmi gizlemesin
    // (kaydederken de sıra böyledir).
    for (final overlay in overlays.whereType<TextEditOverlay>()) {
      _paintOverlay(canvas, overlay);
    }
    for (final overlay in overlays) {
      if (overlay is! TextEditOverlay) _paintOverlay(canvas, overlay);
    }
    if (draft != null) _paintOverlay(canvas, draft!);

    final selected = overlays.where((o) => o.id == selectedId).firstOrNull;
    if (selected != null && selected is! NoteOverlay) {
      final rect = geometry.rectToView(selected.bounds).inflate(4);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        Paint()
          ..color = selectionColor ?? Colors.blue
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  void _paintOverlay(Canvas canvas, PageOverlay overlay) {
    switch (overlay) {
      case MarkupOverlay():
        _paintMarkup(canvas, overlay);
      case InkOverlay():
        _paintStrokes(canvas, overlay.strokes.map((s) => s.map(geometry.toView).toList()), overlay.color, overlay.width * geometry.scale);
      case NoteOverlay():
        break; // Notlar simge widget'ı olarak çizilir (dokunulabilir olsun diye).
      case TextBoxOverlay():
        _paintText(canvas, overlay);
      case ImageOverlay():
        _paintImage(canvas, overlay);
      case SignatureOverlay():
        _paintSignature(canvas, overlay);
      case OcrTextOverlay():
        break; // Görünmez metin katmanı: ekranda çizilmez.
      case TextEditOverlay():
        _paintTextEdit(canvas, overlay);
    }
  }

  /// Düzenlenen satır: özgün satır zemin rengiyle örtülür, yeni metin aynı taban
  /// çizgisine, aynı boyut ve renkle (Noto Sans ile yaklaşık) çizilir.
  void _paintTextEdit(Canvas canvas, TextEditOverlay edit) {
    final line = edit.line;
    final style = line.dominant;
    final size = style.fontSize;
    final dir = line.first.direction;
    final up = line.first.up;
    // Örtü: taban çizgisinin 0,85 em üstünden 0,25 em altına (komşu satırlara taşmasın).
    var start = double.infinity;
    var end = -double.infinity;
    for (final o in line.objects) {
      final b = o.bounds;
      for (final c in [b.topLeft, b.topRight, b.bottomLeft, b.bottomRight]) {
        final along = (c - line.first.origin).dx * dir.dx + (c - line.first.origin).dy * dir.dy;
        start = start < along ? start : along;
        end = end > along ? end : along;
      }
    }
    Offset at(double along, double rise) => line.first.origin + dir * along + up * rise;
    final cover = Path()
      ..moveTo(geometry.toView(at(start - 0.5, 0.85 * size)).dx, geometry.toView(at(start - 0.5, 0.85 * size)).dy)
      ..lineTo(geometry.toView(at(end + 0.5, 0.85 * size)).dx, geometry.toView(at(end + 0.5, 0.85 * size)).dy)
      ..lineTo(geometry.toView(at(end + 0.5, -0.25 * size)).dx, geometry.toView(at(end + 0.5, -0.25 * size)).dy)
      ..lineTo(geometry.toView(at(start - 0.5, -0.25 * size)).dx, geometry.toView(at(start - 0.5, -0.25 * size)).dy)
      ..close();
    canvas.drawPath(cover, Paint()..color = Color(edit.coverColor).withValues(alpha: 1));
    if (edit.text.isEmpty) return;
    final painter = TextPainter(
      text: TextSpan(
        text: edit.text,
        style: TextStyle(
          fontFamily: 'NotoSans',
          fontSize: size * geometry.scale,
          color: Color(style.color).withValues(alpha: 1),
          fontWeight: style.bold ? FontWeight.bold : FontWeight.normal,
          fontStyle: style.italic ? FontStyle.italic : FontStyle.normal,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final origin = geometry.toView(line.first.origin);
    final xAxis = geometry.toView(line.first.origin + dir) - origin;
    canvas
      ..save()
      ..translate(origin.dx, origin.dy)
      ..rotate(xAxis.direction);
    painter.paint(canvas, Offset(0, -painter.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
    canvas.restore();
    painter.dispose();
  }

  void _paintMarkup(Canvas canvas, MarkupOverlay m) {
    final color = Color(m.color);
    for (final rect in m.rects) {
      final r = geometry.rectToView(rect);
      switch (m.kind) {
        case MarkupKind.highlight:
          // Fosforlu kalem etkisi: alttaki metni karartmadan renklendir.
          canvas.drawRect(
            r,
            Paint()
              ..color = color.withValues(alpha: 0.45)
              ..blendMode = BlendMode.multiply,
          );
        case MarkupKind.underline || MarkupKind.strikeout:
          // Çizgi, sayfanın dönüşüne göre metnin altında/ortasında kalmalı: sayfa koordinatında hesapla.
          final thickness = (rect.height * 0.08).clamp(0.6, 3.0);
          final y = m.kind == MarkupKind.underline ? rect.bottom - thickness / 2 : rect.center.dy;
          canvas.drawLine(
            geometry.toView(Offset(rect.left, y)),
            geometry.toView(Offset(rect.right, y)),
            Paint()
              ..color = color
              ..strokeWidth = thickness * geometry.scale,
          );
      }
    }
  }

  void _paintStrokes(Canvas canvas, Iterable<List<Offset>> strokes, int color, double width) {
    final paint = Paint()
      ..color = Color(color)
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final stroke in strokes) {
      if (stroke.isEmpty) continue;
      if (stroke.length == 1) {
        canvas.drawCircle(stroke.first, width / 2, paint..style = PaintingStyle.fill);
        paint.style = PaintingStyle.stroke;
        continue;
      }
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (final p in stroke.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  /// Kutu içeriğini dik düzlemde (punto) çizmek için tuvali hazırlar.
  void _withContentSpace(Canvas canvas, BoxOverlay box, void Function(Size contentSize) draw) {
    final map = BoxMapping(box.rect, box.quarterTurns);
    final content = map.contentSize;
    final center = geometry.toView(box.rect.center);
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(geometry.contentAngle(box.quarterTurns))
      ..scale(geometry.scale)
      ..translate(-content.width / 2, -content.height / 2);
    draw(content);
    canvas.restore();
  }

  void _paintText(Canvas canvas, TextBoxOverlay box) {
    _withContentSpace(canvas, box, (content) {
      final painter = layoutTextBox(box, content.width);
      painter.paint(canvas, Offset.zero);
      painter.dispose();
    });
  }

  void _paintImage(Canvas canvas, ImageOverlay box) {
    final asset = images[box.assetId];
    final image = asset == null ? null : imageCache.imageFor(box.assetId, asset);
    _withContentSpace(canvas, box, (content) {
      final dst = Offset.zero & content;
      if (image == null) {
        canvas.drawRect(dst, Paint()..color = Colors.grey.withValues(alpha: 0.2));
        return;
      }
      canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        dst,
        Paint()..filterQuality = ui.FilterQuality.medium,
      );
    });
  }

  void _paintSignature(Canvas canvas, SignatureOverlay sig) {
    _withContentSpace(canvas, sig, (content) {
      _paintStrokes(
        canvas,
        sig.strokes.map((s) => [for (final p in s) Offset(p.dx * content.width, p.dy * content.height)]),
        sig.color,
        sig.strokeWidthRatio * content.height,
      );
    });
  }

  @override
  bool shouldRepaint(covariant OverlayPainter old) =>
      !identical(old.overlays, overlays) ||
      old.draft != draft ||
      old.selectedId != selectedId ||
      old.geometry.viewRect != geometry.viewRect ||
      old.geometry.quarterTurns != geometry.quarterTurns ||
      !identical(old.images, images);
}
