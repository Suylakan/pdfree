import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfree/features/scan/application/scan_processing.dart';

typedef P = ({double x, double y});

/// Koyu gürültülü zemin üzerinde beyaz "kâğıt" dörtgeni + koyu yazı çubukları.
/// [q] piksel koordinatları (TL, TR, BR, BL).
img.Image synth(int w, int h, List<P> q, {int seed = 1, bool text = true}) {
  final rnd = math.Random(seed);
  final im = img.Image(width: w, height: h, numChannels: 3);
  for (final p in im) {
    final v = 25 + rnd.nextInt(45);
    p.setRgb(v, v, v);
  }
  img.Point pt(double x, double y) => img.Point(x, y);
  img.fillPolygon(im,
      vertices: [for (final c in q) pt(c.x, c.y)],
      color: img.ColorRgb8(232, 232, 228));
  if (text) {
    // Kâğıt uzayında (u, v) çubukları; çift doğrusal eşleme.
    P map(double u, double v) {
      final tx = q[0].x + (q[1].x - q[0].x) * u;
      final ty = q[0].y + (q[1].y - q[0].y) * u;
      final bx = q[3].x + (q[2].x - q[3].x) * u;
      final by = q[3].y + (q[2].y - q[3].y) * u;
      return (x: tx + (bx - tx) * v, y: ty + (by - ty) * v);
    }

    for (var i = 0; i < 10; i++) {
      final v0 = 0.12 + i * 0.08;
      final a = map(0.12, v0), b = map(0.8 - (i % 3) * 0.1, v0);
      final c = map(0.8 - (i % 3) * 0.1, v0 + 0.03), d = map(0.12, v0 + 0.03);
      img.fillPolygon(im,
          vertices: [pt(a.x, a.y), pt(b.x, b.y), pt(c.x, c.y), pt(d.x, d.y)],
          color: img.ColorRgb8(30, 30, 40));
    }
  }
  return im;
}

/// Merkez, boyut ve açıyla dikdörtgen kâğıt köşeleri.
List<P> rectQuad(double cx, double cy, double w, double h, double deg) {
  final a = deg * math.pi / 180, c = math.cos(a), s = math.sin(a);
  P r(double dx, double dy) =>
      (x: cx + dx * c - dy * s, y: cy + dx * s + dy * c);
  return [r(-w / 2, -h / 2), r(w / 2, -h / 2), r(w / 2, h / 2), r(-w / 2, h / 2)];
}

ScanQuad toNorm(List<P> q, int w, int h) => ScanQuad(
      (x: q[0].x / w, y: q[0].y / h),
      (x: q[1].x / w, y: q[1].y / h),
      (x: q[2].x / w, y: q[2].y / h),
      (x: q[3].x / w, y: q[3].y / h),
    );

Future<ScanSource> sourceOf(img.Image im) =>
    ScanSource.decode(Uint8List.fromList(img.encodePng(im)));

img.Image decodeJpg(Uint8List b) => img.decodeJpg(b)!;

double luma(img.Pixel p) => 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;

void main() {
  group('detectDocumentQuad', () {
    final cases = <String, List<P>>{
      'düz': rectQuad(300, 400, 380, 520, 0),
      'döndürülmüş 12°': rectQuad(300, 400, 360, 500, 12),
      'döndürülmüş -20°': rectQuad(290, 410, 340, 480, -20),
      'ofsetli': rectQuad(340, 360, 400, 500, 5),
      'perspektif': [
        (x: 120.0, y: 110.0),
        (x: 500.0, y: 150.0),
        (x: 540.0, y: 690.0),
        (x: 90.0, y: 720.0),
      ],
    };
    for (final e in cases.entries) {
      test(e.key, () async {
        final src = await sourceOf(synth(600, 800, e.value));
        final quad = await detectDocumentQuad(src);
        expect(quad, isNotNull);
        final truth = toNorm(e.value, 600, 800);
        for (var i = 0; i < 4; i++) {
          final a = quad!.corners[i], b = truth.corners[i];
          expect((a.x - b.x).abs(), lessThan(0.03), reason: 'köşe $i x');
          expect((a.y - b.y).abs(), lessThan(0.03), reason: 'köşe $i y');
        }
        expect(quad!.isConvex, isTrue);
      });
    }

    test('kâğıt yok (düz gürültü) → null', () async {
      final rnd = math.Random(7);
      final im = img.Image(width: 400, height: 500, numChannels: 3);
      for (final p in im) {
        final v = rnd.nextInt(256);
        p.setRgb(v, v, v);
      }
      expect(await detectDocumentQuad(await sourceOf(im)), isNull);
    });

    test('tek renkli görüntü → null', () async {
      final im = img.Image(width: 200, height: 200, numChannels: 3);
      img.fill(im, color: img.ColorRgb8(90, 90, 90));
      expect(await detectDocumentQuad(await sourceOf(im)), isNull);
    });
  });

  group('ScanQuad', () {
    test('isConvex / full', () {
      expect(ScanQuad.full.isConvex, isTrue);
      const bow = ScanQuad(
          (x: 0.0, y: 0.0), (x: 1.0, y: 1.0), (x: 1.0, y: 0.0), (x: 0.0, y: 1.0));
      expect(bow.isConvex, isFalse);
    });
  });

  group('processScan', () {
    test('çıktı en-boy oranı kâğıtla uyuşur', () async {
      final q = rectQuad(300, 400, 300, 450, 15); // oran 0.667
      final src = await sourceOf(synth(600, 800, q));
      final r = await processScan(src,
          quad: toNorm(q, 600, 800), filter: ScanFilter.original);
      expect(r.width / r.height, closeTo(300 / 450, 0.03));
      final d = decodeJpg(r.jpegBytes);
      expect(d.width, r.width);
      expect(d.height, r.height);
      // Kâğıt dolduruyor: köşeler beyaza yakın (yazı çubukları dışında).
      expect(luma(d.getPixel(3, 3)), greaterThan(200));
      expect(luma(d.getPixel(d.width - 4, d.height - 4)), greaterThan(200));
    });

    test('maxSide sınırı', () async {
      final q = rectQuad(300, 400, 400, 600, 0);
      final src = await sourceOf(synth(600, 800, q));
      final r = await processScan(src,
          quad: toNorm(q, 600, 800), filter: ScanFilter.original, maxSide: 300);
      expect(math.max(r.width, r.height), 300);
    });

    test('blackWhite yalnızca ~0/255 üretir', () async {
      final q = rectQuad(300, 400, 380, 520, 8);
      final src = await sourceOf(synth(600, 800, q));
      final r = await processScan(src,
          quad: toNorm(q, 600, 800), filter: ScanFilter.blackWhite);
      final d = decodeJpg(r.jpegBytes);
      var extreme = 0, dark = 0;
      for (final p in d) {
        final l = luma(p);
        if (l < 40 || l > 215) extreme++;
        if (l < 40) dark++;
      }
      final n = d.width * d.height;
      expect(extreme / n, greaterThan(0.95));
      // Yazı siyah, kâğıt beyaz: ikisi de var.
      expect(dark / n, greaterThan(0.02));
      expect(dark / n, lessThan(0.4));
    });

    test('grayscale: kanallar eşit', () async {
      final q = rectQuad(300, 400, 380, 520, 0);
      final im = synth(600, 800, q);
      final src = await sourceOf(im);
      final r = await processScan(src,
          quad: toNorm(q, 600, 800), filter: ScanFilter.grayscale);
      final d = decodeJpg(r.jpegBytes);
      final p = d.getPixel(d.width ~/ 2, 2);
      expect((p.r - p.g).abs(), lessThan(6));
      expect((p.g - p.b).abs(), lessThan(6));
    });

    test('enhanced gölgeli arka planı aydınlatır ve eşitler', () async {
      // Soldan sağa 110 → 235 parlaklık gradyanlı "kâğıt" + yazı çubukları.
      const w = 400, h = 500;
      final im = img.Image(width: w, height: h, numChannels: 3);
      for (final p in im) {
        final v = 110 + (125 * p.x / w).round();
        p.setRgb(v, v, v - 6);
      }
      for (var i = 0; i < 12; i++) {
        img.fillRect(im,
            x1: 60,
            y1: 50 + i * 35,
            x2: 300,
            y2: 60 + i * 35,
            color: img.ColorRgb8(30, 30, 30));
      }
      final src = await sourceOf(im);
      final before = await processScan(src,
          quad: ScanQuad.full, filter: ScanFilter.original);
      final after = await processScan(src,
          quad: ScanQuad.full, filter: ScanFilter.enhanced);
      double strip(img.Image d, int x0, int x1) {
        var s = 0.0, n = 0;
        for (var y = 0; y < d.height; y++) {
          for (var x = x0; x < x1; x++) {
            s += luma(d.getPixel(x, y));
            n++;
          }
        }
        return s / n;
      }

      final b = decodeJpg(before.jpegBytes), a = decodeJpg(after.jpegBytes);
      final bl = strip(b, 4, 40), br = strip(b, w - 40, w - 4);
      final al = strip(a, 4, 40), ar = strip(a, w - 40, w - 4);
      expect(al, greaterThan(bl + 40));
      expect((ar - al).abs(), lessThan((br - bl).abs() * 0.4));
      expect(al, greaterThan(200));
      // Yazı hâlâ koyu.
      expect(luma(a.getPixel(150, 55)), lessThan(120));
    });
  });

  group('ScanSource', () {
    test('EXIF yönü uygulanır', () async {
      final im = img.Image(width: 200, height: 100, numChannels: 3);
      img.fill(im, color: img.ColorRgb8(200, 50, 50));
      im.exif.imageIfd.orientation = 6; // 90° saat yönünde göster
      final src = await ScanSource.decode(img.encodeJpg(im));
      expect(src.width, 100);
      expect(src.height, 200);
      expect(src.rgb.length, 100 * 200 * 3);
    });

    test('önizleme 900 px ile sınırlı', () async {
      final im = img.Image(width: 1800, height: 1200, numChannels: 3);
      final src = await sourceOf(im);
      expect(src.previewWidth, 900);
      expect(src.previewHeight, 600);
      final p = await previewScan(src,
          quad: ScanQuad.full, filter: ScanFilter.original);
      expect(math.max(p.width, p.height), lessThanOrEqualTo(900));
    });

    test('geçersiz veri FormatException', () async {
      expect(ScanSource.decode(Uint8List.fromList([1, 2, 3])),
          throwsA(isA<FormatException>()));
    });
  });

  test('quarterTurns döndürür', () async {
    // Sol-üstte kırmızı işaretli 300x200 görüntü.
    final im = img.Image(width: 300, height: 200, numChannels: 3);
    img.fill(im, color: img.ColorRgb8(240, 240, 240));
    img.fillRect(im,
        x1: 0, y1: 0, x2: 59, y2: 59, color: img.ColorRgb8(255, 0, 0));
    final src = await sourceOf(im);
    Future<img.Image> run(int t) async => decodeJpg((await processScan(src,
            quad: ScanQuad.full,
            filter: ScanFilter.original,
            quarterTurns: t,
            jpegQuality: 95))
        .jpegBytes);
    bool red(img.Image d, int x, int y) {
      final p = d.getPixel(x, y);
      return p.r > 180 && p.g < 90;
    }

    final r1 = await run(1);
    expect((r1.width, r1.height), (200, 300));
    expect(red(r1, r1.width - 15, 15), isTrue); // sol-üst → sağ-üst
    final r2 = await run(2);
    expect((r2.width, r2.height), (300, 200));
    expect(red(r2, r2.width - 15, r2.height - 15), isTrue);
    final r3 = await run(3);
    expect(red(r3, 15, r3.height - 15), isTrue);
    final r4 = await run(-1);
    expect(red(r4, 15, r4.height - 15), isTrue);
  });

  test('12 MP zamanlaması (yalnızca yazdırır)', () async {
    const w = 4000, h = 3000;
    final q = rectQuad(2000, 1500, 2300, 2900, 6);
    final im = synth(w, h, q, seed: 3);
    final bytes = Uint8List.fromList(img.encodeJpg(im, quality: 88));
    final sw = Stopwatch()..start();
    final src = await ScanSource.decode(bytes);
    // ignore: avoid_print
    print('decode+orientation+preview: ${sw.elapsedMilliseconds} ms');
    sw.reset();
    final quad = await detectDocumentQuad(src);
    // ignore: avoid_print
    print('detect: ${sw.elapsedMilliseconds} ms -> $quad');
    final use = quad ?? ScanQuad.full;
    for (final f in ScanFilter.values) {
      sw.reset();
      final r = await processScan(src, quad: use, filter: f);
      // ignore: avoid_print
      print('processScan ${f.name}: ${sw.elapsedMilliseconds} ms '
          '(${r.width}x${r.height}, ${r.jpegBytes.length ~/ 1024} KB)');
    }
    for (final f in ScanFilter.values) {
      sw.reset();
      await previewScan(src, quad: use, filter: f);
      // ignore: avoid_print
      print('previewScan ${f.name}: ${sw.elapsedMilliseconds} ms');
    }
    expect(quad, isNotNull);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
