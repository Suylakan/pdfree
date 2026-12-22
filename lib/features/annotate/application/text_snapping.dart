import 'dart:math' as math;
import 'dart:ui';

import '../../../core/pdf/models/page_overlay.dart';

/// Sürükleme ile metin işaretlemenin çekirdeği: kullanıcının başlangıç ve bitiş
/// noktalarına göre metni satır satır kaplayan dikdörtgenleri ve okuma yönlerini bulur.
///
/// [charRects]: sayfadaki her karakterin dikdörtgeni (döndürülmemiş sayfa, sol-üst orijin).
/// Saf fonksiyondur; birim testleriyle doğrulanır.
List<MarkupLine> markupLinesForDrag(List<Rect> charRects, Offset start, Offset end) {
  final usable = <int>[];
  for (var i = 0; i < charRects.length; i++) {
    final r = charRects[i];
    if (r.width > 0.01 && r.height > 0.01) usable.add(i);
  }
  // Taranmış (metinsiz) sayfa: sürüklenen alanın kendisi işaretlenir.
  if (usable.isEmpty) return [MarkupLine(Rect.fromPoints(start, end))];

  final chars = [for (final i in usable) charRects[i]];
  final turns = _readingTurns(chars);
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
        r.left >= current.left - r.height) {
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

/// Her karakterin okuma yönü (çeyrek dönüş). PDF karakter kutuları yönü söylemez; ardışık
/// komşu karakterlerin birbirine göre konumundan çıkarılır.
List<int> _readingTurns(List<Rect> chars) {
  final result = List<int?>.filled(chars.length, null);
  final votes = List.filled(4, 0);
  for (var i = 0; i + 1 < chars.length; i++) {
    final a = chars[i];
    final b = chars[i + 1];
    final step = b.center - a.center;
    final size = math.max(math.max(a.longestSide, b.longestSide), 1.0);
    // Uzaktaki karakter yeni satır ya da başka sütundur; üst üste binen yön göstermez.
    if (step.distance > 2 * size || step.distance < 0.1 * size) continue;
    final turn = step.dx.abs() >= step.dy.abs() ? (step.dx > 0 ? 0 : 2) : (step.dy > 0 ? 1 : 3);
    votes[turn]++;
    result[i] ??= turn;
    result[i + 1] = turn;
  }
  // Tek başına duran karakterler (ör. tablodaki tek rakam) sayfanın genel yönündedir.
  final common = votes.indexOf(votes.reduce(math.max));
  return [for (final turn in result) turn ?? common];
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
