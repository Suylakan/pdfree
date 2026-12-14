import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_objects.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_rewriter.dart';

import 'raw_pdf_builder.dart';

/// İnceleme bulgularının regresyon testleri: maske, kalibre gri, /Matte ve zip bombası.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('pdfree_imgfix_'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// Fotoğraf gibi (çok renkli) ham pikseller.
  Uint8List noise(int w, int h, int channels, int seed) {
    final rnd = Random(seed);
    final out = Uint8List(w * h * channels);
    for (var i = 0; i < out.length; i++) {
      out[i] = (i * 7 + rnd.nextInt(256)) & 0xFF;
    }
    return out;
  }

  String latin1(List<int> bytes) => String.fromCharCodes(bytes);

  String flateImage(int w, int h, String colorSpace, List<int> pixels, {String extra = ''}) {
    final data = zlib.encode(pixels);
    return '<< /Type /XObject /Subtype /Image /Width $w /Height $h /BitsPerComponent 8 '
        '/ColorSpace $colorSpace /Filter /FlateDecode /Length ${data.length} $extra >>\nstream\n${latin1(data)}\nendstream';
  }

  /// Tek sayfa; 6 = resim, 7 = (varsa) maske, 8 = ICC profili.
  Map<int, String> page(Map<int, String> images) => {
    1: '<< /Type /Catalog /Pages 2 0 R >>',
    2: '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    3: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R '
        '/Resources << /XObject << /Im1 6 0 R >> >> >>',
    4: '<< /Length 33 >>\nstream\nq 500 0 0 400 50 50 cm /Im1 Do Q\nendstream',
    ...images,
  };

  ParsedPdf rewrite(Map<int, String> objects) {
    final input = File('${dir.path}/in.pdf')..writeAsBytesSync(buildRawPdf(objects));
    final output = File('${dir.path}/out.pdf')..createSync();
    rewritePdfSync(
      inputPath: input.path,
      outputPath: output.path,
      options: const RewriteOptions(imageCompression: ImageCompression.balanced),
    );
    final parsed = ParsedPdf.file(output.path);
    addTearDown(parsed.close);
    return parsed;
  }

  PdfDict dictOf(ParsedPdf pdf, int num) => (pdf.doc.getObject(num)! as PdfStream).dict;

  test('yumuşak maske (/SMask) JPEG/RGB yapılmaz; küçültülse de gri Flate kalır', () {
    final pdf = rewrite(page({
      6: flateImage(2000, 1500, '/DeviceRGB', noise(2000, 1500, 3, 1), extra: '/SMask 7 0 R'),
      7: flateImage(2000, 1500, '/DeviceGray', noise(2000, 1500, 1, 2)),
    }));
    final mask = dictOf(pdf, 7);
    expect(mask.nameOf('Filter'), 'FlateDecode');
    expect(mask.nameOf('ColorSpace'), 'DeviceGray');
  });

  test('kalibre gri (ICCBased N=1) renk uzayını korur, JPEG/RGB olmaz', () {
    final icc = List<int>.filled(128, 0);
    final pdf = rewrite(page({
      6: flateImage(2000, 1500, '[/ICCBased 8 0 R]', noise(2000, 1500, 1, 3)),
      8: '<< /N 1 /Length ${icc.length} >>\nstream\n${latin1(icc)}\nendstream',
    }));
    final image = dictOf(pdf, 6);
    expect(image.nameOf('Filter'), isNot('DCTDecode'));
    final cs = pdf.doc.resolve(image['ColorSpace']);
    expect(cs, isA<List>());
    expect((cs! as List).first, const PdfName('ICCBased'));
  });

  test('/Matte maskeli resme dokunulmaz (boyutları eşit kalmalı)', () {
    final pdf = rewrite(page({
      6: flateImage(2000, 1500, '/DeviceRGB', noise(2000, 1500, 3, 4), extra: '/SMask 7 0 R'),
      7: flateImage(2000, 1500, '/DeviceGray', noise(2000, 1500, 1, 5), extra: '/Matte [0 0 0]'),
    }));
    expect(dictOf(pdf, 6)['Width'], 2000);
    expect(dictOf(pdf, 7)['Width'], 2000);
  });

  test('zip bombası: beklenenden büyük açılan resim atlanır, çökme yok', () {
    // 64x64 gri resim ama akış ~20 MB sıfıra açılıyor.
    final bomb = zlib.encode(Uint8List(20 * 1024 * 1024));
    final pdf = rewrite(page({
      6: '<< /Type /XObject /Subtype /Image /Width 64 /Height 64 /BitsPerComponent 8 /ColorSpace /DeviceGray '
          '/Filter /FlateDecode /Length ${bomb.length} >>\nstream\n${latin1(bomb)}\nendstream',
    }));
    final image = dictOf(pdf, 6);
    expect(image['Width'], 64);
    expect(image.nameOf('Filter'), 'FlateDecode');
  });

  test('düz RGB fotoğraf yine küçültülüp JPEG olur', () {
    final pdf = rewrite(page({6: flateImage(2000, 1500, '/DeviceRGB', noise(2000, 1500, 3, 6))}));
    final image = dictOf(pdf, 6);
    expect(image.nameOf('Filter'), 'DCTDecode');
    expect(image['Width'], 1600);
  });
}
