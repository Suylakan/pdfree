import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' show PdfVersion;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfree/core/pdf/postprocess/pdf_objects.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_rewriter.dart';
import 'package:pdfrx/pdfrx.dart';

import 'pdfium_save_helper.dart';
import 'raw_pdf_builder.dart';

/// Yeniden yazıcının GERÇEK PDFium çıktısıyla uçtan uca testleri.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  // Her sayfanın benzersiz işareti (sayfa 2 silinecek).
  const markers = ['ALFAMARKER', 'BETAMARKER', 'GAMMAMARKER'];

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('pdfree_rewrite_it_');
    Pdfrx.cacheDirectoryPath = dir.path;
    await pdfrxFlutterInitialize();
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  String path(String name) => '${dir.path}${Platform.pathSeparator}$name';

  /// 3 sayfa: yer imi + metin alanı + onay kutusu + resim + sayfaya özgü işaret.
  Future<String> buildFixture(String name) async {
    final doc = pw.Document(version: PdfVersion.pdf_1_5, compress: false);
    final shared = _photoJpeg(400, 300, seed: 1, quality: 90);
    final page2Only = _photoJpeg(320, 240, seed: 2, quality: 90);
    final flat = img.encodePng(_flatImage(160, 100));
    for (var i = 1; i <= 3; i++) {
      final marker = markers[i - 1];
      doc.addPage(
        pw.Page(
          build: (c) => pw.Column(
            children: [
              pw.Outline(name: 'o$i', title: 'Bolum $i $marker', child: pw.Text('Page $i $marker')),
              pw.TextField(name: 'ad$i', width: 200, height: 20, value: 'deger$i $marker'),
              pw.Checkbox(name: 'cb$i', value: i.isEven),
              pw.Image(pw.MemoryImage(i == 2 ? page2Only : shared), width: 120),
              if (i == 3) pw.Image(pw.MemoryImage(flat), width: 80),
            ],
          ),
        ),
      );
    }
    final file = File(path(name))..writeAsBytesSync(await doc.save());
    return file.path;
  }

  Future<String> pageText(PdfDocument doc, int index) async =>
      (await doc.pages[index].loadStructuredText(ensureLoaded: true)).fullText;

  test('silinen sayfanın izleri temizlenir; kalan sayfalar, yer imleri ve formlar sağlam', () async {
    final source = await buildFixture('fixture.pdf');
    final saved = path('pdfium_saved.pdf');
    await pdfiumDeleteAndSave(source, saved, [1]);
    // PDFium çöp toplamaz: silinen sayfanın içeriği ara dosyada hâlâ duruyor olmalı (testin anlamı).
    expect(String.fromCharCodes(File(saved).readAsBytesSync()), contains('BETAMARKER'));

    final out = path('clean.pdf');
    File(out).createSync();
    final result = rewritePdfSync(inputPath: saved, outputPath: out);
    expect(result.objectsDropped, greaterThan(0));

    // 1) PDFium ile açılır; sayfa sayısı ve metin doğru.
    final doc = await PdfDocument.openFile(out);
    try {
      expect(doc.pages.length, 2);
      expect(await pageText(doc, 0), contains('ALFAMARKER'));
      expect(await pageText(doc, 1), contains('GAMMAMARKER'));
      // Yer imleri: silinen sayfanınki yok, diğerleri doğru sayfayı gösterir.
      final outline = await doc.loadOutline();
      final titles = _flatten(outline).map((n) => n.title).toList();
      expect(titles, hasLength(2));
      expect(titles.any((t) => t.contains('BETAMARKER')), isFalse);
      expect(titles.first, contains('ALFAMARKER'));
      for (final node in _flatten(outline)) {
        expect(node.dest?.pageNumber, isNotNull);
        expect(node.dest!.pageNumber, inInclusiveRange(1, 2));
      }
      // Sayfalar çizilebiliyor.
      final image = await doc.pages[0].render(width: 120, height: 160, fullWidth: 120, fullHeight: 160);
      expect(image, isNotNull);
      image!.dispose();
    } finally {
      await doc.dispose();
    }

    // 2) Silinen sayfanın işareti hiçbir yerde yok (ham dosya + açılmış akışlar + dizeler).
    expect(String.fromCharCodes(File(out).readAsBytesSync()), isNot(contains('BETAMARKER')));
    final parsed = ParsedPdf.file(out);
    addTearDown(parsed.close);
    final text = parsed.allText();
    expect(text, isNot(contains('BETAMARKER')));
    expect(text, contains('ALFAMARKER'));
    expect(text, contains('GAMMAMARKER'));

    // 3) Hiçbir yer imi silinen sayfayı göstermez; AcroForm'da silinen sayfanın widget'ı yok.
    final catalog = parsed.doc.resolveDict(parsed.doc.trailer['Root'])!;
    final livePages = (parsed.doc.resolveDict(catalog['Pages'])!['Kids']! as List).cast<PdfRef>().map((r) => r.num).toSet();
    expect(livePages, hasLength(2));
    var outlineItems = 0;
    var item = parsed.doc.resolveDict(parsed.doc.resolveDict(catalog['Outlines'])!['First']);
    while (item != null) {
      outlineItems++;
      final dest = parsed.doc.resolve(item['Dest']) ?? parsed.doc.resolveDict(item['A'])?['D'];
      if (dest is List && dest.isNotEmpty) {
        expect(dest.first, isA<PdfRef>());
        expect(livePages, contains((dest.first as PdfRef).num));
      }
      item = parsed.doc.resolveDict(item['Next']);
    }
    expect(outlineItems, 2);

    final fields = parsed.doc.resolve(parsed.doc.resolveDict(catalog['AcroForm'])!['Fields'])! as List;
    final names = <String>[];
    void visit(Object? node) {
      final d = parsed.doc.resolveDict(node);
      if (d == null) return;
      final t = d['T'];
      if (t is PdfString) names.add(t.latin1);
      final p = d['P'];
      if (d.nameOf('Subtype') == 'Widget' && p != null) {
        expect(livePages, contains((p as PdfRef).num), reason: 'widget canlı sayfada olmalı');
      }
      final kids = parsed.doc.resolve(d['Kids']);
      if (kids is List) kids.forEach(visit);
    }

    fields.forEach(visit);
    expect(names, containsAll(['ad1', 'cb1', 'ad3', 'cb3']));
    expect(names, isNot(contains('ad2')));
    expect(names, isNot(contains('cb2')));
  });

  test('AES-256 şifreleme: doğru şifre açar, yanlış/eksik şifre PdfPasswordException', () async {
    final source = await buildFixture('enc_src.pdf');
    final saved = path('enc_saved.pdf');
    await pdfiumDeleteAndSave(source, saved, [1]);
    final out = path('encrypted.pdf');
    const password = 'Gizli şifre 123';
    rewritePdfSync(inputPath: saved, outputPath: out, options: const RewriteOptions(userPassword: password));
    expect(String.fromCharCodes(File(out).readAsBytesSync()), isNot(contains('ALFAMARKER')));

    final doc = await PdfDocument.openFile(out, passwordProvider: createSimplePasswordProvider(password));
    try {
      expect(doc.isEncrypted, isTrue);
      expect(doc.pages.length, 2);
      expect(await pageText(doc, 0), contains('ALFAMARKER'));
      expect(await pageText(doc, 1), contains('GAMMAMARKER'));
      final outline = await doc.loadOutline();
      expect(_flatten(outline).first.title, contains('ALFAMARKER')); // şifreli dizeler doğru çözülür
    } finally {
      await doc.dispose();
    }

    await expectLater(PdfDocument.openFile(out), throwsA(isA<PdfPasswordException>()));
    await expectLater(
      PdfDocument.openFile(out, passwordProvider: createSimplePasswordProvider('yanlis')),
      throwsA(isA<PdfPasswordException>()),
    );

    // Şifreli girdi yeniden yazılamaz.
    expect(() => rewritePdfSync(inputPath: out, outputPath: path('x.pdf')), throwsA(isA<PdfRewriteException>()));
  });

  test('resim sıkıştırma (dengeli): büyük fotoğraf küçülür, sayfa hâlâ çizilir', () async {
    final doc = pw.Document(version: PdfVersion.pdf_1_5, compress: true);
    final photo = _photoJpeg(3000, 2000, seed: 3, quality: 95);
    doc.addPage(pw.Page(build: (c) => pw.Center(child: pw.Image(pw.MemoryImage(photo), width: 400))));
    final source = File(path('photo_src.pdf'))..writeAsBytesSync(await doc.save());
    final saved = path('photo_saved.pdf');
    await pdfiumDeleteAndSave(source.path, saved, const []);

    final out = path('photo_small.pdf');
    final progress = <double>[];
    final result = await rewritePdf(
      inputPath: saved,
      outputPath: out,
      options: const RewriteOptions(imageCompression: ImageCompression.balanced),
      onProgress: progress.add,
    );
    expect(result.imagesRecompressed, 1);
    expect(result.outputBytes, lessThan(result.inputBytes ~/ 2));
    expect(progress.last, 1);

    final parsed = ParsedPdf.file(out);
    addTearDown(parsed.close);
    final images = [
      for (final n in parsed.numbers)
        if (parsed[n] case final PdfStream s when s.dict.nameOf('Subtype') == 'Image') s,
    ];
    expect(images, hasLength(1));
    final image = images.single;
    expect(image.dict['Width'], 1600);
    expect(image.dict['Height'], 1067);
    expect(image.dict.nameOf('Filter'), 'DCTDecode');
    expect(image.length, lessThan(photo.length));
    final decoded = img.decodeJpg(parsed.doc.readRaw(image))!;
    expect(decoded.width, 1600);

    final pdf = await PdfDocument.openFile(out);
    try {
      final page = pdf.pages[0];
      final rendered = await page.render(
        width: 200,
        height: 200,
        fullWidth: 200,
        fullHeight: 200 * page.height / page.width,
        backgroundColor: 0xFFFFFFFF,
      );
      expect(rendered, isNotNull);
      // Ortadaki piksel beyaz değil: resim gerçekten çiziliyor.
      final px = rendered!.pixels;
      final center = ((rendered.height ~/ 2) * rendered.width + rendered.width ~/ 2) * 4;
      expect(px[center] + px[center + 1] + px[center + 2], lessThan(3 * 250));
      rendered.dispose();
    } finally {
      await pdf.dispose();
    }
  });

  test('sağlamlık: yeniden yazılmış dosya, dolaylı /Length, bozuk xref', () async {
    // Yeniden yazılmış dosyayı tekrar yaz.
    final source = await buildFixture('again_src.pdf');
    final saved = path('again_saved.pdf');
    await pdfiumDeleteAndSave(source, saved, [1]);
    final once = path('once.pdf');
    final twice = path('twice.pdf');
    rewritePdfSync(inputPath: saved, outputPath: once);
    final second = rewritePdfSync(inputPath: once, outputPath: twice);
    expect(second.objectsDropped, 0);
    var doc = await PdfDocument.openFile(twice);
    expect(doc.pages.length, 2);
    expect(await pageText(doc, 1), contains('GAMMAMARKER'));
    await doc.dispose();

    // Dolaylı /Length (elle yazılmış belge).
    final indirect = writeTemp(dir, 'indirect.pdf', buildRawPdf({
      ...simpleDocument(content: 'BT /F1 24 Tf 72 700 Td (INDIRECTLEN) Tj ET'),
      4: '<< /Length 6 0 R >>\nstream\nBT /F1 24 Tf 72 700 Td (INDIRECTLEN) Tj ET\nendstream',
      6: '42',
    }));
    final indirectOut = path('indirect_out.pdf');
    final r = rewritePdfSync(inputPath: indirect, outputPath: indirectOut);
    expect(r.objectsDropped, 1); // uzunluk nesnesi
    doc = await PdfDocument.openFile(indirectOut);
    expect(await pageText(doc, 0), contains('INDIRECTLEN'));
    await doc.dispose();

    // PDFium çıktısının xref ofsetleri bozulur → doğrusal tarama.
    final corrupted = path('corrupted.pdf');
    File(corrupted).writeAsBytesSync(_corruptXref(File(saved).readAsBytesSync()));
    final corruptedOut = path('corrupted_out.pdf');
    rewritePdfSync(inputPath: corrupted, outputPath: corruptedOut);
    doc = await PdfDocument.openFile(corruptedOut);
    expect(doc.pages.length, 2);
    expect(await pageText(doc, 0), contains('ALFAMARKER'));
    await doc.dispose();
    expect(String.fromCharCodes(File(corruptedOut).readAsBytesSync()), isNot(contains('BETAMARKER')));
  });

  test('gri ham resim: dengeli seviyede JPEG + DeviceRGB olur ve çizilir; yüksekte gri kalır', () async {
    const w = 900;
    const h = 600;
    final rnd = Random(5);
    final gray = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        gray[y * w + x] = ((x * 200 ~/ w) + (y * 40 ~/ h) + rnd.nextInt(15)).clamp(0, 255);
      }
    }
    final imageObj = '<< /Type /XObject /Subtype /Image /Width $w /Height $h /ColorSpace /DeviceGray '
        '/BitsPerComponent 8 /Length ${gray.length} >>\nstream\n${String.fromCharCodes(gray)}\nendstream';
    final objects = {
      ...simpleDocument(content: 'q 300 0 0 200 100 400 cm /Im1 Do Q'),
      3: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R '
          '/Resources << /XObject << /Im1 6 0 R >> >> >>',
      6: imageObj,
    };
    final input = writeTemp(dir, 'gray.pdf', buildRawPdf(objects));

    final balanced = path('gray_balanced.pdf');
    final rb = rewritePdfSync(
      inputPath: input,
      outputPath: balanced,
      options: const RewriteOptions(imageCompression: ImageCompression.balanced),
    );
    expect(rb.imagesRecompressed, 1);
    final pb = ParsedPdf.file(balanced);
    addTearDown(pb.close);
    final ib = pb[6]! as PdfStream;
    expect(ib.dict.nameOf('Filter'), 'DCTDecode');
    expect(ib.dict.nameOf('ColorSpace'), 'DeviceRGB');
    expect(ib.dict['Width'], w);
    final doc = await PdfDocument.openFile(balanced);
    final rendered = await doc.pages[0].render(width: 100, height: 130, fullWidth: 100, fullHeight: 130);
    expect(rendered, isNotNull);
    rendered!.dispose();
    await doc.dispose();

    // high: ham resim JPEG'e çevrilmez ve küçültme gerekmiyorsa yalnızca kayıpsız Flate uygulanır.
    final high = path('gray_high.pdf');
    final rh = rewritePdfSync(
      inputPath: input,
      outputPath: high,
      options: const RewriteOptions(imageCompression: ImageCompression.high),
    );
    expect(rh.imagesRecompressed, 0);
    final ph = ParsedPdf.file(high);
    addTearDown(ph.close);
    final ih = ph[6]! as PdfStream;
    expect(ih.dict.nameOf('ColorSpace'), 'DeviceGray');
    expect(ih.dict.nameOf('Filter'), 'FlateDecode');
    expect(ph.streamData(ih), gray);
  });
}

Iterable<PdfOutlineNode> _flatten(List<PdfOutlineNode> nodes) sync* {
  for (final n in nodes) {
    yield n;
    yield* _flatten(n.children);
  }
}

/// Yumuşak geçişli + gürültülü, fotoğraf benzeri JPEG.
Uint8List _photoJpeg(int w, int h, {required int seed, required int quality}) {
  final rnd = Random(seed);
  final image = img.Image(width: w, height: h);
  final data = image.data!.toUint8List();
  var i = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final n = rnd.nextInt(24) - 12;
      data[i++] = (x * 255 ~/ w + n).clamp(0, 255);
      data[i++] = (y * 255 ~/ h + n).clamp(0, 255);
      data[i++] = ((x + y) * 127 ~/ (w + h) + 64 + n).clamp(0, 255);
    }
  }
  return img.encodeJpg(image, quality: quality);
}

/// Az renkli (çizim benzeri) resim.
img.Image _flatImage(int w, int h) {
  final image = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final c = (x ~/ 40 + y ~/ 25).isEven;
      image.setPixelRgb(x, y, c ? 20 : 240, c ? 120 : 240, c ? 200 : 240);
    }
  }
  return image;
}

/// Klasik xref'teki tüm kullanımdaki ofsetleri 3 bayt kaydırır.
Uint8List _corruptXref(Uint8List bytes) {
  final text = String.fromCharCodes(bytes);
  final xrefAt = text.lastIndexOf('xref');
  final head = text.substring(0, xrefAt);
  final tail = text.substring(xrefAt).replaceAllMapped(RegExp(r'(\d{10}) (\d{5}) n'), (m) {
    final shifted = int.parse(m.group(1)!) + 3;
    return '${shifted.toString().padLeft(10, '0')} ${m.group(2)} n';
  });
  return Uint8List.fromList((head + tail).codeUnits);
}
