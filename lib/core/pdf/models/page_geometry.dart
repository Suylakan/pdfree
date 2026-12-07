import 'dart:math' as math;
import 'dart:ui';

/// Döndürülmemiş sayfa koordinatları ile ekranda görünen (döndürülmüş) sayfa
/// koordinatları arasında dönüşüm.
///
/// - Sayfa koordinatı: döndürülmemiş sayfa, sol-üst orijin, punto.
/// - Görünüm koordinatı: sayfanın ekrandaki dikdörtgeni içinde, sol-üst orijin, piksel.
class PageGeometry {
  const PageGeometry({required this.unrotatedSize, required this.quarterTurns, required this.viewRect});

  /// Sayfanın döndürülmemiş boyutu (punto).
  final Size unrotatedSize;

  /// Toplam saat yönü döndürme (0–3).
  final int quarterTurns;

  /// Sayfanın ekrandaki dikdörtgeni.
  final Rect viewRect;

  /// pdfrx sayfasının görünen boyutundan (döndürülmüş) döndürülmemiş boyutu hesaplar.
  static Size unrotate(Size rotatedSize, int quarterTurns) =>
      quarterTurns.isOdd ? Size(rotatedSize.height, rotatedSize.width) : rotatedSize;

  /// Döndürülmüş (görünen) boyut, punto.
  Size get rotatedSize => quarterTurns.isOdd ? Size(unrotatedSize.height, unrotatedSize.width) : unrotatedSize;

  /// Punto başına piksel.
  double get scale => viewRect.width / rotatedSize.width;

  /// Sayfa → görünüm.
  Offset toView(Offset p) {
    final w = unrotatedSize.width;
    final h = unrotatedSize.height;
    final Offset rotated = switch (quarterTurns & 3) {
      0 => p,
      1 => Offset(h - p.dy, p.dx),
      2 => Offset(w - p.dx, h - p.dy),
      _ => Offset(p.dy, w - p.dx),
    };
    return viewRect.topLeft + rotated * scale;
  }

  /// Görünüm → sayfa.
  Offset toPage(Offset v) {
    final w = unrotatedSize.width;
    final h = unrotatedSize.height;
    final d = (v - viewRect.topLeft) / scale;
    return switch (quarterTurns & 3) {
      0 => d,
      1 => Offset(d.dy, h - d.dx),
      2 => Offset(w - d.dx, h - d.dy),
      _ => Offset(w - d.dy, d.dx),
    };
  }

  Rect rectToView(Rect r) => Rect.fromPoints(toView(r.topLeft), toView(r.bottomRight));

  Rect rectToPage(Rect r) => Rect.fromPoints(toPage(r.topLeft), toPage(r.bottomRight));

  /// Görünümdeki bir kaydırma vektörünü sayfa koordinatına çevirir.
  Offset deltaToPage(Offset delta) => toPage(viewRect.topLeft + delta) - toPage(viewRect.topLeft);

  /// İçeriğin ekranda dik görünmesi için gereken dönüş açısı (radyan).
  /// [contentTurns], içeriğin eklendiği andaki sayfa dönüşüdür.
  double contentAngle(int contentTurns) => ((quarterTurns - contentTurns) & 3) * math.pi / 2;
}
