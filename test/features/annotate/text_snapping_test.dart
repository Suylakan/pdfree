import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/models/glyph_directions.dart';
import 'package:pdfree/core/pdf/models/page_geometry.dart';
import 'package:pdfree/core/pdf/models/page_overlay.dart';
import 'package:pdfree/core/pdf/pdfrx/page_text_rects.dart';
import 'package:pdfree/features/annotate/application/text_snapping.dart';

/// Karakterlere okuma yönü ekler.
List<MarkupChar> _chars(Iterable<Rect> rects, [int turns = 0]) => [for (final r in rects) (rect: r, quarterTurns: turns)];

/// İki satırlık sahte metin: her satırda 10 karakter, karakter başına 10 punto.
List<Rect> _twoLines() => [
  for (var i = 0; i < 10; i++) Rect.fromLTWH(10.0 + i * 10, 100, 9, 12), // 1. satır
  Rect.zero, // satır sonu (boyutsuz)
  for (var i = 0; i < 10; i++) Rect.fromLTWH(10.0 + i * 10, 120, 9, 12), // 2. satır
];

void main() {
  test('tek satır içinde sürükleme: yalnızca aradaki karakterler', () {
    final lines = markupLinesForDrag(_chars(_twoLines()), const Offset(32, 105), const Offset(65, 106));
    expect(lines, hasLength(1));
    expect(lines.single.rect.left, 30);
    expect(lines.single.rect.right, 69);
  });

  test('iki satıra yayılan sürükleme: satır başına bir dikdörtgen', () {
    final lines = markupLinesForDrag(_chars(_twoLines()), const Offset(52, 104), const Offset(33, 125));
    expect(lines, hasLength(2));
    expect(lines[0].rect.top, 100);
    expect(lines[0].rect.left, 50);
    expect(lines[1].rect.top, 120);
    expect(lines[1].rect.right, 39);
  });

  test('geriye doğru sürükleme de aynı sonucu verir', () {
    final forward = markupLinesForDrag(_chars(_twoLines()), const Offset(32, 105), const Offset(65, 106));
    final backward = markupLinesForDrag(_chars(_twoLines()), const Offset(65, 106), const Offset(32, 105));
    expect(backward, forward);
  });

  test('metinsiz (taranmış) sayfada sürüklenen alan işaretlenir', () {
    final lines = markupLinesForDrag(const [], const Offset(10, 10), const Offset(50, 30));
    expect(lines.single, const MarkupLine(Rect.fromLTRB(10, 10, 50, 30)));
    expect(markupLinesForDrag(const [], const Offset(10, 10), const Offset(50, 10.5)), isEmpty, reason: 'alan yok');
  });

  for (final viewTurns in [0, 1, 2, 3]) {
    test('metinsiz sayfa $viewTurns çeyrek dönük gösteriliyorken çizgi ekranda altta kalır', () {
      const page = Size(300, 400);
      final geometry = PageGeometry(
        unrotatedSize: page,
        quarterTurns: viewTurns,
        viewRect: Offset.zero & (viewTurns.isOdd ? page.flipped : page),
      );
      // Ekranda yatay bir satır boyunca sürükleme.
      const drag = Rect.fromLTRB(60, 100, 220, 120);
      final line = markupLinesForDrag(
        const [],
        geometry.toPage(drag.topLeft),
        geometry.toPage(drag.bottomRight),
        viewTurns: viewTurns,
      ).single;
      final (a, b) = line.strokeFor(MarkupKind.underline);
      final (from, to) = (geometry.toView(a), geometry.toView(b));
      expect(from.dx, closeTo(60, 1e-6));
      expect(to.dx, closeTo(220, 1e-6));
      expect(from.dy, closeTo(120, 1));
      expect(to.dy, closeTo(from.dy, 1e-6));
    });
  }

  test('sağdan sola yazı (Arapça) baş aşağı sayılmaz ve bölünmez', () {
    final chars = _chars([for (var i = 0; i < 8; i++) Rect.fromLTRB(200 - i * 7.0, 50, 206 - i * 7.0, 60)]);
    final line = markupLinesForDrag(chars, const Offset(203, 55), const Offset(154, 55)).single;
    expect(line, const MarkupLine(Rect.fromLTRB(151, 50, 206, 60)));
    expect(line.strokeFor(MarkupKind.underline).$1.dy, greaterThan(58));
  });

  group('döndürülmüş metin', () {
    /// [_twoLines]'ı sayfada [turns] çeyrek döndürür (saat yönünde, 300x300 sayfa).
    Rect turn(Rect r, int turns) {
      var out = r;
      for (var i = 0; i < turns; i++) {
        out = Rect.fromLTRB(300 - out.bottom, out.left, 300 - out.top, out.right);
      }
      return out;
    }

    Offset turnPoint(Offset p, int turns) => turn(p & Size.zero, turns).topLeft;

    for (final turns in [0, 1, 2, 3]) {
      test('$turns çeyrek dönük iki satır: satırlar ve okuma yönü bulunur', () {
        final chars = [for (final r in _twoLines()) r == Rect.zero ? r : turn(r, turns)];
        final lines = markupLinesForDrag(
          _chars(chars, turns),
          turnPoint(const Offset(52, 104), turns),
          turnPoint(const Offset(33, 125), turns),
        );
        final upright = markupLinesForDrag(_chars(_twoLines()), const Offset(52, 104), const Offset(33, 125));
        expect(lines, [for (final l in upright) MarkupLine(turn(l.rect, turns), quarterTurns: turns)]);
      });
    }

    test('altı çizgi metnin altında, üstü çizgi ortasında kalır', () {
      // Yukarıdan aşağı okunan satır: metnin altı SOLDADIR.
      const down = MarkupLine(Rect.fromLTWH(100, 50, 20, 200), quarterTurns: 1);
      final (from, to) = down.strokeFor(MarkupKind.underline);
      expect(from.dx, closeTo(100 + down.strokeWidth / 2, 1e-9));
      expect((from.dy, to.dy), (50, 250));
      expect(to.dx, from.dx);
      // Aşağıdan yukarı okunan satır: metnin altı SAĞDADIR.
      const up = MarkupLine(Rect.fromLTWH(100, 50, 20, 200), quarterTurns: 3);
      expect(up.strokeFor(MarkupKind.underline).$1.dx, closeTo(120 - up.strokeWidth / 2, 1e-9));
      expect(up.strokeFor(MarkupKind.strikeout), (const Offset(110, 250), const Offset(110, 50)));
      // Dönüksüz satır eskisi gibi.
      const flat = MarkupLine(Rect.fromLTWH(10, 10, 100, 12));
      expect(flat.strokeFor(MarkupKind.underline).$1.dy, closeTo(22 - flat.strokeWidth / 2, 1e-9));
    });

    test('yatay sayfadaki dikey kenar yazısı kendi yönünde, tek rakam yatay işaretlenir', () {
      final chars = [
        ..._chars(_twoLines()),
        ..._chars([const Rect.fromLTWH(250, 60, 8, 12)]), // tablodaki tek rakam
        ..._chars([for (var i = 0; i < 6; i++) Rect.fromLTWH(280, 200 - i * 9.0, 12, 8)], 3), // aşağıdan yukarı
      ];
      final side = markupLinesForDrag(chars, const Offset(286, 205), const Offset(286, 158));
      expect(side.single.quarterTurns, 3);
      expect(side.single.rect, const Rect.fromLTRB(280, 155, 292, 208));
      final digit = markupLinesForDrag(chars, const Offset(253, 65), const Offset(255, 66));
      expect(digit.single, const MarkupLine(Rect.fromLTWH(250, 60, 8, 12)));
    });
  });

  group('karakter yönleri', () {
    List<int> turnsOf(String text, List<int> glyphTurns) => [
      for (final c in directChars(text, List.filled(text.length, Rect.zero), GlyphDirections(glyphTurns))) c.quarterTurns,
    ];

    test('boşluklar önündeki karakterin yönünü alır; birleşen boşluk eşlemeyi bozmaz', () {
      // Yerleşim "ab  \n cd"yi "ab cd" yapmış olabilir: PDFium yalnızca harfleri sayar.
      expect(turnsOf('ab cd', [0, 0, 1, 1]), [0, 0, 0, 1, 1]);
      expect(turnsOf(' ab', [3, 3]), [3, 3, 3]);
      expect(turnsOf('', const []), isEmpty);
    });

    test('sayı tutmazsa sayfanın genel yönü kullanılır', () {
      expect(turnsOf('abc', [1, 1, 0, 1]), [1, 1, 1]);
      expect(turnsOf('abc', const []), [0, 0, 0]);
    });

    test('/ActualText dilimleri okuma yönünde yeniden dizilir; gerçek harf kutularına dokunulmaz', () {
      const box = Rect.fromLTRB(100, 50, 104, 90);
      final slices = [for (var i = 0; i < 4; i++) Rect.fromLTRB(100.0 + i, 50, 101.0 + i, 90)];
      const run = [(start: 0, end: 4)];
      List<Rect> laidOut(int turns, List<Rect> rects) => [
        for (final c in directChars('abcd', rects, GlyphDirections(List.filled(4, turns), actualTextRuns: run))) c.rect,
      ];
      expect(laidOut(0, slices), slices);
      expect(laidOut(1, slices).first, const Rect.fromLTRB(100, 50, 104, 60));
      expect(laidOut(2, slices).first, const Rect.fromLTRB(103, 50, 104, 90));
      expect(laidOut(3, slices).first, const Rect.fromLTRB(100, 80, 104, 90));
      for (final turns in [1, 2, 3]) {
        expect(laidOut(turns, slices).reduce((a, b) => a.expandToInclude(b)), box);
      }
      final real = [for (var i = 0; i < 4; i++) Rect.fromLTRB(100, 80.0 - i * 10, 104, 89.0 - i * 10)];
      expect(laidOut(3, real), real);
    });
  });
}
