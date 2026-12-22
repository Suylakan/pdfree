import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/text_lines.dart';

/// Yatay metin nesnesi: [x] başlangıç, [y] taban çizgisi, her karakter 0,5 em genişlikte.
PdfTextObject obj(int index, String text, double x, double y, {double size = 10, int font = 1, int color = 0xFF000000, int mode = 0}) {
  final width = text.length * size * 0.5;
  return PdfTextObject(
    index: index,
    text: text,
    bounds: Rect.fromLTRB(x, y - size * 0.8, x + width, y + size * 0.2),
    origin: Offset(x, y),
    direction: const Offset(1, 0),
    fontSize: size,
    fontKey: font,
    fontName: 'F$font',
    color: color,
    renderMode: mode,
  );
}

void main() {
  group('groupTextLines', () {
    test('aynı taban çizgisindeki yakın nesneler tek satır; kelime boşluğu eklenir', () {
      final lines = groupTextLines([
        obj(0, 'Merhaba', 10, 100),
        obj(1, 'dünya', 50, 100), // 'Merhaba' 10..45, boşluk 5 > 0,2 em
        obj(2, 'İkinci satır', 10, 120),
      ]);
      expect(lines.map((l) => l.text), ['Merhaba dünya', 'İkinci satır']);
      expect(lines.first.ranges, [(0, 7), (8, 13)]);
      expect(lines.first.runs, hasLength(1));
    });

    test('bitişik nesneler arasına boşluk eklenmez; okuma sırası yukarıdan aşağı, soldan sağa', () {
      final lines = groupTextLines([
        obj(0, 'alt', 10, 200),
        obj(1, 'Üs', 10, 100),
        obj(2, 'tü', 20, 100), // 'Üs' 10..20 → bitişik
      ]);
      expect(lines.map((l) => l.text), ['Üstü', 'alt']);
    });

    test('büyük boşluk (tablo sütunu) satırı böler; görünmez ve boş metin atlanır', () {
      final lines = groupTextLines([
        obj(0, 'Ad', 10, 100),
        obj(1, 'Soyad', 200, 100),
        obj(2, 'OCR', 10, 140, mode: 3),
        obj(3, '   ', 10, 160),
      ]);
      expect(lines.map((l) => l.text), ['Ad', 'Soyad']);
    });

    test('biçim değişimi ayrı grup (run) oluşturur', () {
      final line = groupTextLines([
        obj(0, 'Normal ', 10, 100),
        obj(1, 'kalın', 45, 100, font: 2),
        obj(2, ' yazı', 70, 100),
      ]).single;
      expect(line.text, 'Normal kalın yazı');
      expect([for (final r in line.runs) (r.first, r.last, r.start, r.end)], [(0, 0, 0, 7), (1, 1, 7, 12), (2, 2, 12, 17)]);
      expect(line.dominant.index, 0);
    });

    test('döndürülmüş satır (90°) kendi yönünde gruplanır', () {
      PdfTextObject vertical(int i, String t, double y) => PdfTextObject(
        index: i,
        text: t,
        bounds: Rect.fromLTWH(92, y - t.length * 5, 10, t.length * 5),
        origin: Offset(100, y),
        direction: const Offset(0, -1), // aşağıdan yukarı
        fontSize: 10,
        fontKey: 1,
        fontName: 'F',
        color: 0xFF000000,
        renderMode: 0,
      );
      final lines = groupTextLines([vertical(0, 'Dikey', 300), vertical(1, 'yazı', 270)]);
      expect(lines.single.text, 'Dikey yazı');
    });
  });

  group('planLineEdit', () {
    PdfTextLine line(List<PdfTextObject> objects) => groupTextLines(objects).single;
    final mixed = [obj(0, 'Normal ', 10, 100), obj(1, 'kalın', 45, 100, font: 2), obj(2, ' yazı', 70, 100)];

    test('değişiklik yok → null', () {
      expect(planLineEdit(line(mixed), 'Normal kalın yazı'), isNull);
    });

    test('tek nesnedeki değişiklik yalnızca o nesneyi yeniden yazar', () {
      expect(planLineEdit(line(mixed), 'Normal KALIN yazı'), const TextLineEdit(1, 1, 'KALIN'));
      expect(planLineEdit(line(mixed), 'Normal kalın yazılar'), const TextLineEdit(2, 2, ' yazılar'));
      expect(planLineEdit(line(mixed), 'Anormal kalın yazı'), const TextLineEdit(0, 0, 'Anormal '));
    });

    test('nesneleri aşan değişiklik ilk nesnenin biçimiyle birleştirilir', () {
      expect(planLineEdit(line(mixed), 'Normal ince yazı'), const TextLineEdit(1, 1, 'ince'));
      expect(planLineEdit(line(mixed), 'Normalkalınyazı'), const TextLineEdit(0, 2, 'Normalkalınyazı'));
      expect(planLineEdit(line(mixed), ''), const TextLineEdit(0, 2, ''));
    });

    test('nesneler arasındaki boşluk', () {
      final spaced = line([obj(0, 'A', 10, 100), obj(1, 'B', 20, 100, font: 2)]);
      expect(spaced.text, 'A B');
      expect(planLineEdit(spaced, 'A XB'), const TextLineEdit(1, 1, 'XB'));
      expect(planLineEdit(spaced, 'AX B'), const TextLineEdit(0, 0, 'AX'));
      // Aradaki boşluk silinirse / değişirse sağdaki nesne biçimiyle kalır, yalnızca yaklaşır.
      expect(planLineEdit(spaced, 'AB'), const TextLineEdit(0, 0, 'A', closesGap: true));
      expect(planLineEdit(spaced, 'A-B'), const TextLineEdit(0, 0, 'A-', closesGap: true));
    });

    test('dokunulmayan kelimeler yeniden yazılmaz', () {
      final words = line([obj(0, 'bir', 10, 100), obj(1, 'iki', 30, 100), obj(2, 'üç', 50, 100)]);
      expect(words.text, 'bir iki üç');
      expect(planLineEdit(words, 'bir İKİ üç'), const TextLineEdit(1, 1, 'İKİ'));
      expect(planLineEdit(words, 'bir üç'), const TextLineEdit(1, 1, '', closesGap: true));
      expect(planLineEdit(words, 'bir iki'), const TextLineEdit(2, 2, ''));
      expect(planLineEdit(words, 'birüç'), const TextLineEdit(0, 1, 'bir', closesGap: true));
      expect(planLineEdit(words, 'iki üç'), const TextLineEdit(0, 0, '', closesGap: true));
    });

    test('vekil çift (emoji) ortadan bölünmez', () {
      final emoji = line([obj(0, 'a😀b', 10, 100)]);
      final edit = planLineEdit(emoji, 'a😁b')!;
      expect(edit.replacement, 'a😁b');
    });
  });
}
