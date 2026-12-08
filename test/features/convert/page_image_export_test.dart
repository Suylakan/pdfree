import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdfree/features/convert/application/export_images_settings.dart';
import 'package:pdfree/features/convert/application/page_image_export.dart';

/// [width]×[height] BGRA tampon: her piksel (r, g, b), alfa 255.
Uint8List solidBgra(int width, int height, {required int r, required int g, required int b}) {
  final data = Uint8List(width * height * 4);
  for (var i = 0; i < data.length; i += 4) {
    data[i] = b;
    data[i + 1] = g;
    data[i + 2] = r;
    data[i + 3] = 255;
  }
  return data;
}

void main() {
  group('pagePixelSize (dpi → piksel)', () {
    // A4 = 595,28 × 841,89 punto
    const a4w = 21.0 * 72 / 2.54, a4h = 29.7 * 72 / 2.54;

    test('A4: 72 dpi = punto, 150 ve 300 dpi orantılı (yuvarlanmış)', () {
      expect(pagePixelSize(a4w, a4h, 72), (width: 595, height: 842));
      expect(pagePixelSize(a4w, a4h, 150), (width: 1240, height: 1754));
      expect(pagePixelSize(a4w, a4h, 300), (width: 2480, height: 3508));
    });

    test('yatay sayfa ve en az 1 piksel', () {
      expect(pagePixelSize(842, 595, 72), (width: 842, height: 595));
      expect(pagePixelSize(0.2, 0.1, 72), (width: 1, height: 1));
    });

    test('çok büyük sayfa piksel / kenar sınırına orantılı küçültülür', () {
      // 100 × 50 inç afiş, 300 dpi → 30000 × 15000 (450 MP) olurdu.
      final big = pagePixelSize(7200, 3600, 300, maxPixels: 1000000, maxSide: 100000);
      expect(big.width * big.height, lessThanOrEqualTo(1000000 + big.width + big.height));
      expect(big.width / big.height, closeTo(2, 0.01));

      final wide = pagePixelSize(7200, 360, 300, maxSide: 4000);
      expect(wide.width, 4000);
      expect(wide.height, 200);
    });
  });

  group('dosya adları', () {
    test('sayfa numarası hanesi sayfa sayısına göre', () {
      expect(pageNumberWidth(1), 1);
      expect(pageNumberWidth(9), 1);
      expect(pageNumberWidth(10), 2);
      expect(pageNumberWidth(150), 3);
      expect(pageNumberWidth(0), 1);
    });

    test('sıfırla doldurulmuş sayfa resmi adı ve uzantı', () {
      expect(pageImageFileName('rapor', 7, PageImageFormat.png, padTo: 3), 'rapor-007.png');
      expect(pageImageFileName('rapor', 120, PageImageFormat.jpeg, padTo: 3), 'rapor-120.jpg');
      expect(pageImageFileName('rapor', 4, PageImageFormat.png), 'rapor-4.png');
      expect(pageImageFileName('Yıllık Rapor', 2, PageImageFormat.jpeg, padTo: 2), 'Yıllık Rapor-02.jpg');
    });

    test('çakışma eki: (2), (3) …', () {
      expect(numberedFileName('rapor-001.png', 1), 'rapor-001.png');
      expect(numberedFileName('rapor-001.png', 2), 'rapor-001 (2).png');
      expect(numberedFileName('ad', 3), 'ad (3)');
      expect(numberedFileName('a.b.jpg', 2), 'a.b (2).jpg');

      final taken = {'s-1.png', 's-1 (2).png'};
      expect(uniqueFileName('s-1.png', taken.contains), 's-1 (3).png');
      expect(uniqueFileName('s-2.png', taken.contains), 's-2.png');
    });

    test('belge adından ön ad', () {
      expect(exportBaseName('Rapor.pdf'), 'Rapor');
      expect(exportBaseName('a.b.pdf'), 'a.b');
      expect(exportBaseName('Sözleşme'), 'Sözleşme');
      expect(exportBaseName('Rapor.PDF'), 'Rapor');
      expect(exportBaseName('.pdf'), 'belge');
      expect(exportBaseName('.gizli.pdf'), 'gizli');
      expect(exportBaseName('   .pdf', fallback: 'x'), 'x');
    });
  });

  group('piksel dönüştürme ve kodlama', () {
    test('BGRA → RGB (alfa atılır)', () {
      final bgra = Uint8List.fromList([10, 20, 30, 255, 1, 2, 3, 0]);
      expect(bgraToRgb(bgra, 2, 1), [30, 20, 10, 3, 2, 1]);
      expect(() => bgraToRgb(Uint8List(4), 2, 1), throwsArgumentError);
    });

    test('PNG: boyut, renkler ve dpi bilgisi korunur', () {
      final png = encodePageImage(solidBgra(3, 2, r: 200, g: 100, b: 50), 3, 2, PageImageFormat.png, dpi: 150);
      final decoder = img.PngDecoder();
      final image = decoder.decode(png)!;
      expect(image.width, 3);
      expect(image.height, 2);
      expect(image.numChannels, 3, reason: 'alfa kanalı yazılmamalı');
      final pixel = image.getPixel(2, 1);
      expect([pixel.r, pixel.g, pixel.b], [200, 100, 50]);
      expect(decoder.info.pixelDimensions, img.PngPhysicalPixelDimensions.dpi(150));
    });

    test('JPEG: boyut ve yaklaşık renk', () {
      final jpg = encodePageImage(solidBgra(16, 8, r: 30, g: 120, b: 200), 16, 8, PageImageFormat.jpeg);
      expect(jpg.sublist(0, 2), [0xFF, 0xD8], reason: 'JPEG imzası');
      final image = img.decodeJpg(jpg)!;
      expect(image.width, 16);
      expect(image.height, 8);
      final pixel = image.getPixel(8, 4);
      expect(pixel.r.toDouble(), closeTo(30, 6));
      expect(pixel.g.toDouble(), closeTo(120, 6));
      expect(pixel.b.toDouble(), closeTo(200, 6));
    });
  });

  group('dosya işlemleri', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('pdfree_images_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('arka planda kodlayıp dosyaya yazar', () async {
      final out = p.join(dir.path, 'sayfa.png');
      await encodePageImageToFile(
        TransferableTypedData.fromList([solidBgra(4, 3, r: 0, g: 0, b: 0)]),
        width: 4,
        height: 3,
        format: PageImageFormat.png,
        dpi: 72,
        outputPath: out,
      );
      final image = img.decodePng(File(out).readAsBytesSync())!;
      expect((image.width, image.height), (4, 3));
    });

    test('var olan dosyanın üzerine yazılmaz: "(2)" eklenir', () async {
      final existing = File(p.join(dir.path, 'rapor-1.png'))..writeAsStringSync('eski');
      final first = await createUniqueFile(dir, 'rapor-1.png');
      final second = await createUniqueFile(dir, 'rapor-1.png');
      expect(p.basename(first.path), 'rapor-1 (2).png');
      expect(p.basename(second.path), 'rapor-1 (3).png');
      expect(existing.readAsStringSync(), 'eski');
      expect(await createUniqueFile(dir, 'yeni.jpg'), isA<File>().having((f) => p.basename(f.path), 'ad', 'yeni.jpg'));
    });

    test('olmayan klasörde hata verir (sonsuz döngüye girmez)', () async {
      final missing = Directory(p.join(dir.path, 'yok'));
      await expectLater(createUniqueFile(missing, 'a.png'), throwsA(isA<FileSystemException>()));
    });

    test('ZIP: dosyalar sıkıştırmadan, adlarıyla eklenir', () async {
      final a = File(p.join(dir.path, 'r-1.png'))..writeAsBytesSync([1, 2, 3]);
      final b = File(p.join(dir.path, 'r-2.png'))..writeAsBytesSync([4, 5]);
      final zip = p.join(dir.path, 'r-sayfalar.zip');
      await zipFiles([a.path, b.path], zip);

      final archive = ZipDecoder().decodeBytes(File(zip).readAsBytesSync());
      expect(archive.files.map((f) => f.name), ['r-1.png', 'r-2.png']);
      expect(archive.files.first.readBytes(), [1, 2, 3]);
      expect(archive.files.last.readBytes(), [4, 5]);
    });
  });

  group('seçenekler', () {
    test('varsayılanlar: tüm sayfalar, PNG, 150 dpi; son seçim hatırlanır', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(exportImagesSettingsProvider), const ExportImagesSettings());
      expect(const ExportImagesSettings().allPages, isTrue);
      expect(const ExportImagesSettings().format, PageImageFormat.png);
      expect(const ExportImagesSettings().dpi, 150);

      const chosen = ExportImagesSettings(allPages: false, format: PageImageFormat.jpeg, dpi: 300);
      container.read(exportImagesSettingsProvider.notifier).remember(chosen);
      expect(container.read(exportImagesSettingsProvider), chosen);
      expect(chosen.copyWith(dpi: 72), const ExportImagesSettings(allPages: false, format: PageImageFormat.jpeg, dpi: 72));
    });

    test('biçim uzantısı ve MIME türü', () {
      expect(PageImageFormat.png.extension, 'png');
      expect(PageImageFormat.png.mimeType, 'image/png');
      expect(PageImageFormat.jpeg.extension, 'jpg');
      expect(PageImageFormat.jpeg.mimeType, 'image/jpeg');
      expect(kPageImageDpis, [72, 150, 300]);
    });
  });
}
