import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/features/annotate/application/text_snapping.dart';

/// İki satırlık sahte metin: her satırda 10 karakter, karakter başına 10 punto.
List<Rect> _twoLines() => [
  for (var i = 0; i < 10; i++) Rect.fromLTWH(10.0 + i * 10, 100, 9, 12), // 1. satır
  Rect.zero, // satır sonu (boyutsuz)
  for (var i = 0; i < 10; i++) Rect.fromLTWH(10.0 + i * 10, 120, 9, 12), // 2. satır
];

void main() {
  test('tek satır içinde sürükleme: yalnızca aradaki karakterler', () {
    final rects = markupRectsForDrag(_twoLines(), const Offset(32, 105), const Offset(65, 106));
    expect(rects, hasLength(1));
    expect(rects.single.left, 30);
    expect(rects.single.right, 69);
  });

  test('iki satıra yayılan sürükleme: satır başına bir dikdörtgen', () {
    final rects = markupRectsForDrag(_twoLines(), const Offset(52, 104), const Offset(33, 125));
    expect(rects, hasLength(2));
    expect(rects[0].top, 100);
    expect(rects[0].left, 50);
    expect(rects[1].top, 120);
    expect(rects[1].right, 39);
  });

  test('geriye doğru sürükleme de aynı sonucu verir', () {
    final forward = markupRectsForDrag(_twoLines(), const Offset(32, 105), const Offset(65, 106));
    final backward = markupRectsForDrag(_twoLines(), const Offset(65, 106), const Offset(32, 105));
    expect(backward, forward);
  });

  test('metinsiz (taranmış) sayfada sürüklenen alan işaretlenir', () {
    final rects = markupRectsForDrag(const [], const Offset(10, 10), const Offset(50, 30));
    expect(rects.single, const Rect.fromLTRB(10, 10, 50, 30));
  });
}
