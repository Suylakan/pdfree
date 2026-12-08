import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/scan_models.dart';

/// Resmin üzerinde belge dörtgenini gösterir; dört köşe tutamacı parmak ya da fareyle
/// sürüklenir. Köşeler resmin içinde kalır ve dörtgen hep dışbükey olur.
///
/// [quad] dışarıdan değişince (ör. "Kenarları bul") yeni konuma yumuşakça kayar.
class QuadEditor extends StatefulWidget {
  const QuadEditor({required this.image, required this.quad, required this.onChanged, this.onChangeEnd, super.key});

  /// Gösterilecek (yönü düzeltilmiş) resim.
  final ui.Image image;

  final ScanQuad quad;
  final ValueChanged<ScanQuad> onChanged;

  /// Sürükleme bitince.
  final VoidCallback? onChangeEnd;

  /// Tutamacın yakalanma yarıçapı (dokunmatikte büyük hedef).
  static const double hitRadius = 36;

  /// Resmin çevresinde bırakılan boşluk: köşedeki tutamaçlar da tutulabilsin.
  static const double inset = 28;

  /// Dörtgenin izin verilen en küçük alanı (normalize birim kare = 1).
  static const double minArea = 0.01;

  /// [image] boyutunun [size] alanında (kenar boşluğu bırakılarak) kapladığı dikdörtgen.
  static Rect imageRectFor(Size size, Size image) {
    final box = (Offset.zero & size).deflate(inset);
    if (box.isEmpty || image.isEmpty) return Rect.zero;
    final scale = math.min(box.width / image.width, box.height / image.height);
    return Rect.fromCenter(center: box.center, width: image.width * scale, height: image.height * scale);
  }

  @override
  State<QuadEditor> createState() => _QuadEditorState();
}

class _QuadEditorState extends State<QuadEditor> with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );

  /// Kayma animasyonunun başlangıcı.
  late ScanQuad _from = widget.quad;

  /// Sürüklenen köşe (0..3: sol-üst, sağ-üst, sağ-alt, sol-alt).
  int? _active;
  int? _hover;
  bool _touch = false;
  ScanPoint _startCorner = (x: 0, y: 0);
  Offset _startPointer = Offset.zero;
  Rect _imageRect = Rect.zero;

  @override
  void didUpdateWidget(QuadEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Sürükleme dışındaki değişiklikler (otomatik bulma, tüm resim) animasyonla.
    if (widget.quad != oldWidget.quad && _active == null) {
      _from = _shown(oldWidget.quad);
      _animation.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  /// Ekranda gösterilen (animasyon sırasında ara) dörtgen.
  ScanQuad _shown([ScanQuad? target]) {
    final to = target ?? widget.quad;
    if (!_animation.isAnimating) return to;
    final t = Curves.easeOutCubic.transform(_animation.value);
    ScanPoint lerp(ScanPoint a, ScanPoint b) => (x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t);
    final a = _from.corners, b = to.corners;
    return ScanQuad(lerp(a[0], b[0]), lerp(a[1], b[1]), lerp(a[2], b[2]), lerp(a[3], b[3]));
  }

  Offset _toLocal(ScanPoint p) => Offset(_imageRect.left + p.x * _imageRect.width, _imageRect.top + p.y * _imageRect.height);

  /// [position]'a en yakın köşe (yakalanma yarıçapı içindeyse).
  int? _cornerAt(Offset position) {
    int? best;
    var bestDistance = QuadEditor.hitRadius;
    final corners = widget.quad.corners;
    for (var i = 0; i < 4; i++) {
      final d = (_toLocal(corners[i]) - position).distance;
      if (d <= bestDistance) {
        best = i;
        bestDistance = d;
      }
    }
    return best;
  }

  void _onPanStart(DragStartDetails details) {
    final corner = _cornerAt(details.localPosition);
    if (corner == null) return;
    _animation.value = 1; // süren kayma animasyonunu bitir
    setState(() {
      _active = corner;
      _touch = details.kind == PointerDeviceKind.touch || details.kind == PointerDeviceKind.stylus;
      _startCorner = widget.quad.corners[corner];
      _startPointer = details.localPosition;
    });
    HapticFeedback.selectionClick();
  }

  void _onPanUpdate(DragUpdateDetails details) {
    final active = _active;
    if (active == null || _imageRect.isEmpty) return;
    final delta = details.localPosition - _startPointer;
    final point = (
      x: (_startCorner.x + delta.dx / _imageRect.width).clamp(0.0, 1.0),
      y: (_startCorner.y + delta.dy / _imageRect.height).clamp(0.0, 1.0),
    );
    final candidate = switch (active) {
      0 => widget.quad.copyWith(topLeft: point),
      1 => widget.quad.copyWith(topRight: point),
      2 => widget.quad.copyWith(bottomRight: point),
      _ => widget.quad.copyWith(bottomLeft: point),
    };
    // İçbükey / çok küçük dörtgene izin verme: köşe son geçerli yerinde kalır.
    if (candidate == widget.quad || !candidate.isConvex || candidate.area < QuadEditor.minArea) return;
    widget.onChanged(candidate);
  }

  void _onPanEnd() {
    if (_active == null) return;
    setState(() => _active = null);
    widget.onChangeEnd?.call();
  }

  void _onHover(PointerHoverEvent event) {
    final corner = _cornerAt(event.localPosition);
    if (corner != _hover) setState(() => _hover = corner);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        _imageRect = QuadEditor.imageRectFor(size, Size(widget.image.width.toDouble(), widget.image.height.toDouble()));
        final active = _active;
        return MouseRegion(
          cursor: active != null
              ? SystemMouseCursors.grabbing
              : (_hover != null ? SystemMouseCursors.grab : MouseCursor.defer),
          onHover: _onHover,
          onExit: (_) {
            if (_hover != null) setState(() => _hover = null);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onPanStart: _onPanStart,
            onPanUpdate: _onPanUpdate,
            onPanEnd: (_) => _onPanEnd(),
            onPanCancel: _onPanEnd,
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned.fromRect(
                  rect: _imageRect,
                  child: RawImage(image: widget.image, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
                ),
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _animation,
                    builder: (context, _) => CustomPaint(
                      painter: _QuadPainter(
                        quad: _shown(),
                        imageRect: _imageRect,
                        active: active,
                        hover: _hover,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                ),
                // Parmak köşeyi örtmesin: dokunmatikte sürüklerken büyüteç.
                if (active != null && _touch) _magnifier(size, _toLocal(widget.quad.corners[active]), scheme),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _magnifier(Size area, Offset focal, ColorScheme scheme) {
    const diameter = 112.0;
    const gap = 96.0;
    // Varsayılan: parmağın üstünde; yer yoksa yanında (boş tarafta).
    final Offset center;
    if (focal.dy - gap - diameter / 2 >= 0) {
      center = focal.translate(0, -gap);
    } else {
      center = focal.translate(focal.dx > area.width / 2 ? -gap - 16 : gap + 16, diameter / 4);
    }
    return Positioned(
      left: center.dx - diameter / 2,
      top: center.dy - diameter / 2,
      child: IgnorePointer(
        child: RawMagnifier(
          size: const Size.square(diameter),
          magnificationScale: 2.5,
          focalPointOffset: focal - center,
          decoration: MagnifierDecoration(
            shape: CircleBorder(side: BorderSide(color: scheme.primary, width: 2)),
            shadows: const [BoxShadow(color: Color(0x55000000), blurRadius: 8, offset: Offset(0, 2))],
          ),
          child: Center(child: Icon(Icons.add, size: 18, color: scheme.primary)),
        ),
      ),
    );
  }
}

class _QuadPainter extends CustomPainter {
  _QuadPainter({
    required this.quad,
    required this.imageRect,
    required this.active,
    required this.hover,
    required this.color,
  });

  final ScanQuad quad;
  final Rect imageRect;
  final int? active;
  final int? hover;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (imageRect.isEmpty) return;
    final points = [
      for (final c in quad.corners)
        Offset(imageRect.left + c.x * imageRect.width, imageRect.top + c.y * imageRect.height),
    ];
    final outline = Path()..addPolygon(points, true);
    // Belge dışını karart.
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(imageRect)
      ..addPolygon(points, true);
    canvas.drawPath(shade, Paint()..color = const Color(0x73000000));
    canvas.drawPath(
      outline,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
    // Tutamaçlar: içi saydam halka (köşenin kendisi görünür kalsın).
    for (var i = 0; i < 4; i++) {
      final radius = i == active ? 16.0 : (i == hover ? 14.0 : 12.0);
      canvas.drawCircle(points[i], radius, Paint()..color = color.withValues(alpha: 0.22));
      canvas.drawCircle(
        points[i],
        radius + 1.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = const Color(0xCCFFFFFF),
      );
      canvas.drawCircle(
        points[i],
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_QuadPainter old) =>
      old.quad != quad || old.imageRect != imageRect || old.active != active || old.hover != hover || old.color != color;
}
