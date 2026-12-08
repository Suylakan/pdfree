import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdfree/features/convert/application/page_image_export.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../helpers/pdf_fixtures.dart';

/// Sayfaları resme çevirmenin GERÇEK PDFium ile uçtan uca testi.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late String pdfPath;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('pdfree_render_');
    Pdfrx.cacheDirectoryPath = dir.path;
    await pdfrxFlutterInitialize();
    // pdf paketinin varsayılan sayfası A4: 595,28 × 841,89 punto.
    pdfPath = await writeTestPdf(dir, name: 'iki.pdf', pageCount: 2);
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  Future<Directory> outDir(String name) => Directory(p.join(dir.path, name)).create();

  img.Image decode(String path) => img.decodeImage(File(path).readAsBytesSync())!;

  /// Sayfada yazı ("Page N") var mı? Köşeler beyaz, ortada koyu piksel olmalı.
  void expectRenderedPage(img.Image image) {
    final corner = image.getPixel(2, 2);
    expect([corner.r, corner.g, corner.b], [255, 255, 255], reason: 'zemin beyaz');
    var dark = 0;
    for (final pixel in image) {
      if (pixel.luminance < 128) dark++;
    }
    expect(dark, greaterThan(0), reason: 'sayfa metni çizilmeli');
  }

  for (final (dpi, width, height) in [(72, 595, 842), (150, 1240, 1754)]) {
    test('$dpi dpi PNG: her sayfa doğru piksel boyutunda ayrı dosyaya yazılır', () async {
      final out = await outDir('png$dpi');
      final progress = <(int, int)>[];
      final files = await renderPdfPagesToImages(
        pdfPath: pdfPath,
        format: PageImageFormat.png,
        dpi: dpi,
        targetPath: (i, n) => p.join(out.path, pageImageFileName('iki', i + 1, PageImageFormat.png, padTo: 3)),
        onPageDone: (done, total) => progress.add((done, total)),
      );

      expect(files.map(p.basename), ['iki-001.png', 'iki-002.png']);
      expect(progress, [(1, 2), (2, 2)]);
      for (final file in files) {
        final image = decode(file);
        expect((image.width, image.height), (width, height));
        expectRenderedPage(image);
      }
    });
  }

  test('JPEG, iki sayfa aynı anda kodlanırken de sıra ve boyutlar doğru', () async {
    final out = await outDir('jpeg');
    final files = await renderPdfPagesToImages(
      pdfPath: pdfPath,
      format: PageImageFormat.jpeg,
      dpi: 72,
      parallelism: 2,
      targetPath: (i, _) => p.join(out.path, 'sayfa-${i + 1}.jpg'),
    );
    expect(files.map(p.basename), ['sayfa-1.jpg', 'sayfa-2.jpg']);
    for (final file in files) {
      final bytes = File(file).readAsBytesSync();
      expect(bytes.sublist(0, 2), [0xFF, 0xD8]);
      final image = img.decodeJpg(bytes)!;
      expect((image.width, image.height), (595, 842));
    }
  });

  test('iptal: süren kodlama bitirilir, sonraki sayfa kodlanmaz', () async {
    final out = await outDir('iptal');
    var stop = false;
    final targets = <String>[];
    final done = <int>[];
    await expectLater(
      renderPdfPagesToImages(
        pdfPath: pdfPath,
        format: PageImageFormat.png,
        dpi: 72,
        targetPath: (i, _) {
          final path = p.join(out.path, 'sayfa-${i + 1}.png');
          targets.add(path);
          return path;
        },
        // İlk sayfa bitince kullanıcı "İptal"e basar.
        onPageDone: (count, _) {
          done.add(count);
          stop = true;
        },
        shouldStop: () => stop,
      ),
      throwsA(isA<PageImageExportCancelled>()),
    );
    expect(done, [1]);
    // Süren kodlama beklendiği için ilk dosya tam yazılmıştır (yarım değil).
    expect(decode(targets.first).width, 595);
    // İkinci sayfa (iptalden önce çizilmişti) kodlanıp yazılmaz.
    expect(targets, hasLength(2));
    expect(File(targets.last).existsSync(), isFalse);
  });

  test('yazılamayan hedefte hata fırlatılır ve belge kapatılır', () async {
    final missing = p.join(dir.path, 'olmayan', 'klasor');
    await expectLater(
      renderPdfPagesToImages(
        pdfPath: pdfPath,
        format: PageImageFormat.png,
        dpi: 72,
        targetPath: (i, _) => p.join(missing, 'sayfa-$i.png'),
      ),
      throwsA(isA<FileSystemException>()),
    );
  });
}
