import 'dart:math' as math;
import 'dart:ui';

/// Sürükleme ile metin işaretlemenin çekirdeği: kullanıcının başlangıç ve bitiş
/// noktalarına göre metni satır satır kaplayan dikdörtgenleri bulur.
///
/// [charRects]: sayfadaki her karakterin dikdörtgeni (döndürülmemiş sayfa, sol-üst orijin).
/// Saf fonksiyondur; birim testleriyle doğrulanır.
List<Rect> markupRectsForDrag(List<Rect> charRects, Offset start, Offset end) {
  final usable = <int>[];
  for (var i = 0; i < charRects.length; i++) {
    final r = charRects[i];
    if (r.width > 0.01 && r.height > 0.01) usable.add(i);
  }
  // Taranmış (metinsiz) sayfa: sürüklenen alanın kendisi işaretlenir.
  if (usable.isEmpty) return [Rect.fromPoints(start, end)];

  final a = _nearest(charRects, usable, start);
  final b = _nearest(charRects, usable, end);
  final from = math.min(a, b);
  final to = math.max(a, b);

  final lines = <Rect>[];
  Rect? line;
  for (final i in usable) {
    if (i < from || i > to) continue;
    final r = charRects[i];
    if (line == null) {
      line = r;
      continue;
    }
    final sameLine = r.center.dy >= line.top && r.center.dy <= line.bottom && r.left >= line.left - r.height;
    if (sameLine) {
      line = line.expandToInclude(r);
    } else {
      lines.add(line);
      line = r;
    }
  }
  if (line != null) lines.add(line);
  return lines;
}

int _nearest(List<Rect> rects, List<int> indexes, Offset p) {
  var best = indexes.first;
  var bestDistance = double.infinity;
  for (final i in indexes) {
    final r = rects[i];
    final dx = p.dx < r.left ? r.left - p.dx : (p.dx > r.right ? p.dx - r.right : 0.0);
    final dy = p.dy < r.top ? r.top - p.dy : (p.dy > r.bottom ? p.dy - r.bottom : 0.0);
    // Dikey mesafe daha önemli: satır seçimi yatay mesafeden önce gelir.
    final d = dx * dx + 4 * dy * dy;
    if (d < bestDistance) {
      bestDistance = d;
      best = i;
      if (d == 0) break;
    }
  }
  return best;
}
