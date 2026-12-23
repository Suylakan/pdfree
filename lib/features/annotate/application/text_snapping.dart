import 'dart:math' as math;
import 'dart:ui';

import '../../../core/pdf/models/page_overlay.dart';

/// Sayfadaki bir karakter: kutusu (döndürülmemiş sayfa, sol-üst orijin) ve okuma yönü
/// (saat yönünde çeyrek dönüş; 0 = soldan sağa, 1 = yukarıdan aşağı).
typedef MarkupChar = ({Rect rect, int quarterTurns});

/// Sürükleme ile metin işaretlemenin çekirdeği: kullanıcının başlangıç ve bitiş
/// noktalarına göre metni satır satır kaplayan dikdörtgenleri ve okuma yönlerini bulur.
///
/// [viewTurns]: sayfanın ekrandaki dönüşü; yalnızca metinsiz sayfada kullanılır.
/// Saf fonksiyondur; birim testleriyle doğrulanır.
List<MarkupLine> markupLinesForDrag(List<MarkupChar> pageChars, Offset start, Offset end, {int viewTurns = 0}) {
  final usable = [
    for (final c in pageChars)
      if (c.rect.width > 0.01 && c.rect.height > 0.01) c,
  ];
  // Taranmış (metinsiz) sayfa: sürüklenen alanın kendisi, ekranda göründüğü yönde işaretlenir.
  if (usable.isEmpty) {
    final area = Rect.fromPoints(start, end);
    if (area.width <= 1 || area.height <= 1) return const [];
    return [MarkupLine(area, quarterTurns: (4 - viewTurns) % 4)];
  }

  final chars = [for (final c in usable) c.rect];
  final turns = [for (final c in usable) c.quarterTurns];
  final a = _nearest(chars, turns, start);
  final b = _nearest(chars, turns, end);

  final lines = <MarkupLine>[];
  Rect? line; // okuma yönüne çevrilmiş uzayda
  var lineTurns = 0;
  void close() {
    if (line case final rect?) lines.add(MarkupLine(_fromReading(rect, lineTurns), quarterTurns: lineTurns));
  }

  for (var i = math.min(a, b); i <= math.max(a, b); i++) {
    final r = _toReading(chars[i], turns[i]);
    final current = line;
    if (current != null &&
        turns[i] == lineTurns &&
        r.center.dy >= current.top &&
        r.center.dy <= current.bottom &&
        // Sağdan sola yazıda (Arapça, İbranice) satır sola doğru uzar.
        r.right >= current.left - r.height) {
      line = current.expandToInclude(r);
      continue;
    }
    close();
    line = r;
    lineTurns = turns[i];
  }
  close();
  return lines;
}

/// [r]'yi, metnin soldan sağa ve satırların yukarıdan aşağı ilerlediği uzaya çevirir.
Rect _toReading(Rect r, int turns) => switch (turns) {
  1 => Rect.fromLTRB(r.top, -r.right, r.bottom, -r.left),
  2 => Rect.fromLTRB(-r.right, -r.bottom, -r.left, -r.top),
  3 => Rect.fromLTRB(-r.bottom, r.left, -r.top, r.right),
  _ => r,
};

/// [_toReading]'in tersi.
Rect _fromReading(Rect r, int turns) => _toReading(r, (4 - turns) % 4);

int _nearest(List<Rect> chars, List<int> turns, Offset p) {
  var best = 0;
  var bestDistance = double.infinity;
  for (var i = 0; i < chars.length; i++) {
    final r = chars[i];
    final dx = p.dx < r.left ? r.left - p.dx : (p.dx > r.right ? p.dx - r.right : 0.0);
    final dy = p.dy < r.top ? r.top - p.dy : (p.dy > r.bottom ? p.dy - r.bottom : 0.0);
    final (along, across) = turns[i].isOdd ? (dy, dx) : (dx, dy);
    // Satırlar arası mesafe daha önemli: satır seçimi, satır içi mesafeden önce gelir.
    final d = along * along + 4 * across * across;
    if (d < bestDistance) {
      bestDistance = d;
      best = i;
      if (d == 0) break;
    }
  }
  return best;
}
