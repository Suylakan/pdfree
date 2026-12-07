import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/models/page_geometry.dart';
import 'package:pdfree/features/document/application/export_plan_builder.dart';

void main() {
  const a4 = Size(595, 842);

  group('PageGeometry', () {
    for (var turns = 0; turns < 4; turns++) {
      test('$turns × 90°: sayfa ↔ görünüm dönüşümü birbirinin tersidir', () {
        final rotated = turns.isOdd ? const Size(842, 595) : a4;
        final g = PageGeometry(
          unrotatedSize: a4,
          quarterTurns: turns,
          viewRect: Offset(30, 40) & (rotated * 0.5),
        );
        for (final p in const [Offset.zero, Offset(100, 200), Offset(595, 842), Offset(300, 10)]) {
          final back = g.toPage(g.toView(p));
          expect(back.dx, closeTo(p.dx, 1e-9));
          expect(back.dy, closeTo(p.dy, 1e-9));
        }
        expect(g.scale, closeTo(0.5, 1e-9));
      });
    }

    test('90° döndürülmüş sayfada sol-üst köşe görünümde sağ-üste gider', () {
      final g = PageGeometry(unrotatedSize: a4, quarterTurns: 1, viewRect: Offset.zero & const Size(842, 595));
      expect(g.toView(Offset.zero), const Offset(842, 0));
    });

    test('içerik açısı: eklendiği dönüşte dik, sayfa döndükçe birlikte döner', () {
      final g = PageGeometry(unrotatedSize: a4, quarterTurns: 1, viewRect: Offset.zero & const Size(842, 595));
      expect(g.contentAngle(1), 0);
      expect(g.contentAngle(0), closeTo(math.pi / 2, 1e-12));
    });
  });

  group('BoxMapping', () {
    test('dönüşsüz: içerik koordinatı = kutu konumu', () {
      final m = BoxMapping(const Rect.fromLTWH(10, 20, 100, 50), 0);
      expect(m.contentSize, const Size(100, 50));
      expect(m.toPage(Offset.zero), const Offset(10, 20));
      expect(m.toPage(const Offset(100, 50)), const Offset(110, 70));
    });

    test('90°: içerik boyutu yer değiştirir, köşeler kutunun içinde kalır', () {
      final m = BoxMapping(const Rect.fromLTWH(10, 20, 50, 100), 1);
      expect(m.contentSize, const Size(100, 50));
      final rect = const Rect.fromLTWH(10, 20, 50, 100);
      for (final c in const [Offset.zero, Offset(100, 0), Offset(0, 50), Offset(100, 50)]) {
        final p = m.toPage(c);
        expect(rect.inflate(1e-9).contains(p), isTrue, reason: '$c → $p');
      }
    });
  });
}
