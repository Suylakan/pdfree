import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/ocr/ocr_processing.dart';

void main() {
  group('algılama girişi', () {
    test('uzun kenar istenen boya ölçeklenir, kenarlar 32 katı; BGR + ImageNet normalizasyonu', () {
      // 100x50 kırmızı resim
      final rgba = Uint8List(100 * 50 * 4);
      for (var i = 0; i < 100 * 50; i++) {
        rgba[i * 4] = 255;
        rgba[i * 4 + 3] = 255;
      }
      final input = prepareDetInput(rgba, 100, 50, longSide: 960);
      expect(input.width % 32, 0);
      expect(input.height % 32, 0);
      expect(input.width, 960);
      expect(input.height, 480);
      final plane = input.width * input.height;
      // Kanal 0 = B (0), kanal 2 = R (1.0)
      expect(input.data[0], closeTo((0 - 0.485) / 0.229, 1e-4));
      expect(input.data[2 * plane], closeTo((1 - 0.406) / 0.225, 1e-4));
    });
  });

  group('DB son işlemi', () {
    Float32List map(int w, int h, List<(int, int, int, int)> rects) {
      final prob = Float32List(w * h);
      for (final (x0, y0, x1, y1) in rects) {
        for (var y = y0; y < y1; y++) {
          for (var x = x0; x < x1; x++) {
            prob[y * w + x] = 0.9;
          }
        }
      }
      return prob;
    }

    test('iki satır bulunur, okuma sırasıyla, genişletilip kaynak ölçeğine çevrilir', () {
      final prob = map(200, 100, [(20, 60, 180, 70), (10, 10, 120, 22)]);
      final boxes = detectBoxes(prob, 200, 100, scaleX: 2, scaleY: 2);
      expect(boxes, hasLength(2));
      // Önce üstteki satır
      expect(boxes[0].top, lessThan(boxes[1].top));
      final first = boxes[0].points;
      // Kaynak ölçeği (÷2) ve genişletme: x 10..120 → yaklaşık 3..62
      expect(first[0].x, lessThan(5));
      expect(first[1].x, greaterThan(60));
      expect(first[0].y, lessThan(5));
      expect(first[2].y, greaterThan(11));
    });

    test('düşük puanlı ve çok küçük bileşenler atılır', () {
      final prob = Float32List(100 * 100);
      for (var y = 10; y < 20; y++) {
        for (var x = 10; x < 60; x++) {
          prob[y * 100 + x] = 0.4; // eşik üstü ama kutu puanı 0.6 altı
        }
      }
      prob[50 * 100 + 50] = 0.9; // tek piksel
      expect(detectBoxes(prob, 100, 100, scaleX: 1, scaleY: 1), isEmpty);
    });

    test('döndürülmüş dikdörtgenin en küçük alanlı kutusu açıyı bulur', () {
      final pts = <OcrPoint>[];
      const angle = 0.2;
      for (var u = -50.0; u <= 50; u += 1) {
        for (var v = -10.0; v <= 10; v += 1) {
          pts.add((x: 100 + u * math.cos(angle) - v * math.sin(angle), y: 100 + u * math.sin(angle) + v * math.cos(angle)));
        }
      }
      final r = minAreaRect(convexHull(pts));
      expect(r.angle, closeTo(angle, 0.02));
      expect(r.width, closeTo(100, 1.5));
      expect(r.height, closeTo(20, 1.5));
    });

    test('dörtgen köşeleri sol-üst, sağ-üst, sağ-alt, sol-alt sırasına konur', () {
      final q = orderQuad([(x: 10, y: 5), (x: 0, y: 0), (x: 0, y: 5), (x: 10, y: 0)]);
      expect(q, [(x: 0.0, y: 0.0), (x: 10.0, y: 0.0), (x: 10.0, y: 5.0), (x: 0.0, y: 5.0)]);
    });
  });

  group('kırpma ve tanıma girişi', () {
    test('eksene hizalı dörtgen kırpması kaynağın o bölgesidir; dikey satır döndürülür', () {
      final rgba = Uint8List(40 * 20 * 4);
      for (var y = 0; y < 20; y++) {
        for (var x = 0; x < 40; x++) {
          rgba[(y * 40 + x) * 4] = x * 5;
          rgba[(y * 40 + x) * 4 + 3] = 255;
        }
      }
      final crop = cropQuad(rgba, 40, 20, [(x: 10, y: 5), (x: 30, y: 5), (x: 30, y: 15), (x: 10, y: 15)]);
      expect((crop.width, crop.height), (20, 10));
      expect(crop.rgba[0], closeTo(10 * 5, 6));
      final tall = cropQuad(rgba, 40, 20, [(x: 0, y: 0), (x: 4, y: 0), (x: 4, y: 20), (x: 0, y: 20)]);
      expect(tall.width, greaterThan(tall.height), reason: 'dikey metin yatay okunur');
    });

    test('toplu giriş 48 piksel yükseklik, en az 320 genişlik; gruplar bellek sınırını aşmaz', () {
      final crops = [LineCrop(Uint8List(10 * 10 * 4), 10, 10), LineCrop(Uint8List(200 * 10 * 4), 200, 10)];
      final batch = prepareRecBatch(crops);
      expect(batch.count, 2);
      expect(batch.width, 960); // 48 × (200/10)
      expect(batch.data.length, 2 * 3 * 48 * 960);

      final many = List.generate(20, (_) => LineCrop(Uint8List(300 * 10 * 4), 300, 10));
      final plan = planRecBatches(many, classes: 18710, maxBytes: 32 << 20);
      for (final group in plan) {
        final steps = (48 * 30 / 8).ceil();
        expect(group.length * steps * 18710 * 4, lessThanOrEqualTo(32 << 20));
      }
      expect(plan.expand((g) => g).toList(), List.generate(20, (i) => i));
    });
  });

  group('CTC çözme', () {
    test('tekrarlar birleşir, boşluklar atılır, son sınıf boşluk karakteridir', () {
      const dict = ['a', 'b', 'ı'];
      // sınıflar: 0 boş, 1 a, 2 b, 3 ı, 4 boşluk
      final seq = [1, 1, 0, 1, 4, 2, 2, 3];
      const classes = 5;
      final probs = Float32List(seq.length * classes);
      for (var t = 0; t < seq.length; t++) {
        probs[t * classes + seq[t]] = 0.9;
      }
      final out = ctcDecode(probs, 1, seq.length, classes, dict);
      expect(out.single.text, 'aa bı');
      expect(out.single.confidence, closeTo(0.9, 1e-6));
    });

    test('Türkçe satırda aksanlı İ düzeltilir, başka dilde dokunulmaz', () {
      expect(normalizeTurkishOcr('GÍRÍŞ YAPILMAZ'), 'GİRİŞ YAPILMAZ');
      expect(normalizeTurkishOcr('Árbol, día'), 'Árbol, día');
    });

    test('büyük harfli kelimedeki küçük i düzeltilir; sayfa Türkçeyse tek başına satır da', () {
      expect(normalizeTurkishOcr('GiRİŞ YAPILMAZ'), 'GİRİŞ YAPILMAZ');
      expect(normalizeTurkishOcr('iZMiR İLi'), 'İZMİR İLİ');
      expect(normalizeTurkishOcr('YAPıLMAZ'), 'YAPILMAZ');
      // Türkçe değilse noktasız büyük I
      expect(normalizeTurkishOcr('PiNK FLOYD'), 'PINK FLOYD');
      expect(normalizeTurkishOcr('MíO'), 'MÍO');
      // Karışık yazımlı kelimeler korunur
      expect(normalizeTurkishOcr('iPhone ve Ali'), 'iPhone ve Ali');
      expect(normalizeTurkishOcr('Ai'), 'Ai');
      // Tek satır Türkçe ipucu içermiyor ama sayfa Türkçe
      expect(looksTurkish(['DÍLEKÇE', 'Öğrenci İşleri']), isTrue);
      expect(looksTurkish(['INÍCIO DA AÇÃO']), isFalse);
      expect(normalizeTurkishOcr('DÍLEKÇE', turkish: true), 'DİLEKÇE');
      expect(normalizeTurkishOcr('DÍLEKÇE', turkish: false), 'DÍLEKÇE');
    });
  });
}
