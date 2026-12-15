import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_content_scan.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_objects.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_rewriter.dart';
import 'package:pdfrx/pdfrx.dart';

import 'raw_pdf_builder.dart';

/// Ortak / miras kaynak sözlüğü budaması: silinen sayfanın resim, font ve formları kalmaz.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUpAll(() async {
    final cache = Directory.systemTemp.createTempSync('pdfree_prune_cache_');
    Pdfrx.cacheDirectoryPath = cache.path;
    await pdfrxFlutterInitialize();
  });
  setUp(() => dir = Directory.systemTemp.createTempSync('pdfree_prune_'));
  tearDown(() => dir.deleteSync(recursive: true));

  String stream(String content, {String extra = ''}) =>
      '<< /Length ${content.length} $extra >>\nstream\n$content\nendstream';

  /// 2x2 gri ham resim.
  String image(String marker) => '<< /Type /XObject /Subtype /Image /Width 2 /Height 2 /BitsPerComponent 8 '
      '/ColorSpace /DeviceGray /Length 4 /Name /$marker >>\nstream\n${String.fromCharCodes([0, 255, 255, 0])}\nendstream';

  const keepContent = 'q 100 0 0 100 50 50 cm /ImA Do Q BT /F1 24 Tf 50 300 Td (KEEPTEXT) Tj ET';

  /// 3 = canlı sayfa, 5 = silinmiş sayfa (ağaçta değil). 10 = ortak kaynaklar.
  Map<int, String> fixture({bool inherited = false, String pageContent = keepContent, String contentExtra = ''}) => {
    1: '<< /Type /Catalog /Pages 2 0 R >>',
    2: '<< /Type /Pages /Kids [3 0 R] /Count 1 ${inherited ? '/Resources 10 0 R' : ''} >>',
    3: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 400] /Contents 4 0 R ${inherited ? '' : '/Resources 10 0 R'} >>',
    4: stream(pageContent, extra: contentExtra),
    5: '<< /Type /Page /MediaBox [0 0 400 400] /Contents 6 0 R /Resources 10 0 R >>',
    6: stream('q 100 0 0 100 0 0 cm /ImB Do Q BT /F2 12 Tf (GONE) Tj ET'),
    10: '<< /ProcSet [/PDF /ImageB /Text] /XObject << /ImA 11 0 R /ImB 12 0 R >> /Font << /F1 13 0 R /F2 14 0 R >> >>',
    11: image('KEEPIMAGE'),
    12: image('SECRETIMAGE'),
    13: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    14: '<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>',
  };

  (ParsedPdf, String) rewrite(Map<int, String> objects) {
    final input = File('${dir.path}/in.pdf')..writeAsBytesSync(buildRawPdf(objects));
    final output = File('${dir.path}/out.pdf')..createSync();
    rewritePdfSync(inputPath: input.path, outputPath: output.path);
    final parsed = ParsedPdf.file(output.path);
    addTearDown(parsed.close);
    return (parsed, output.path);
  }

  String raw(String path) => String.fromCharCodes(File(path).readAsBytesSync());

  test('ortak dolaylı /Resources: silinen sayfanın resmi ve fontu atılır; canlı sayfa çizilir', () async {
    final (pdf, path) = rewrite(fixture());
    expect(pdf.doc.getObject(12), isNull, reason: 'silinen sayfanın resmi');
    expect(pdf.doc.getObject(14), isNull, reason: 'yalnızca silinen sayfanın fontu');
    expect(pdf.doc.getObject(11), isNotNull);
    expect(pdf.doc.getObject(13), isNotNull);
    expect(raw(path), isNot(contains('SECRETIMAGE')));
    final resources = pdf.doc.getObject(10)! as PdfDict;
    expect((resources['XObject']! as PdfDict).keys, ['ImA']);
    expect(resources.containsKey('ProcSet'), isTrue, reason: '/ProcSet asla budanmaz');

    final doc = await PdfDocument.openFile(path);
    addTearDown(doc.dispose);
    final page = doc.pages.single;
    expect((await page.loadStructuredText(ensureLoaded: true)).fullText, contains('KEEPTEXT'));
    final rendered = await page.render(width: 100, height: 100, fullWidth: 100, fullHeight: 100);
    expect(rendered, isNotNull);
    rendered!.dispose();
  });

  test('sayfa ağacından miras alınan /Resources da budanır', () {
    final (pdf, path) = rewrite(fixture(inherited: true));
    expect(pdf.doc.getObject(12), isNull);
    expect(pdf.doc.getObject(11), isNotNull);
    expect(raw(path), isNot(contains('SECRETIMAGE')));
  });

  test('içerik çözülemiyorsa (bilinmeyen filtre) hiçbir şey budanmaz', () {
    final (pdf, _) = rewrite(fixture(contentExtra: '/Filter /LZWDecode'));
    expect(pdf.doc.getObject(12), isNotNull);
    expect(pdf.doc.getObject(14), isNotNull);
  });

  test('taranmayan bir nesne de aynı sözlüğü kullanıyorsa (AcroForm /DR) dokunulmaz', () {
    final objects = fixture()..[1] = '<< /Type /Catalog /Pages 2 0 R /AcroForm << /Fields [] /DR 10 0 R >> >>';
    final (pdf, _) = rewrite(objects);
    expect(pdf.doc.getObject(12), isNotNull);
  });

  test('FPDI tarzı: her kaynak sayfa bir Form XObject; silinenin formu ve resmi gider', () {
    final objects = fixture(pageContent: '/TPL1 Do')
      ..[6] = stream('/TPL2 Do')
      ..[10] = '<< /XObject << /TPL1 20 0 R /TPL2 21 0 R >> >>'
      ..[20] = stream('q 100 0 0 100 0 0 cm /Im Do Q', extra: '/Type /XObject /Subtype /Form /BBox [0 0 400 400] /Resources << /XObject << /Im 11 0 R >> >>')
      ..[21] = stream('q 100 0 0 100 0 0 cm /Im Do Q', extra: '/Type /XObject /Subtype /Form /BBox [0 0 400 400] /Resources << /XObject << /Im 12 0 R >> >>');
    final (pdf, path) = rewrite(objects);
    expect(pdf.doc.getObject(21), isNull);
    expect(pdf.doc.getObject(12), isNull);
    expect(pdf.doc.getObject(20), isNotNull);
    expect(pdf.doc.getObject(11), isNotNull);
    expect(raw(path), isNot(contains('SECRETIMAGE')));
  });

  test('renk uzayları (DefaultRGB vb.) asla budanmaz', () {
    final objects = fixture()
      ..[10] = '<< /XObject << /ImA 11 0 R /ImB 12 0 R >> /Font << /F1 13 0 R /F2 14 0 R >> '
          '/ColorSpace << /DefaultRGB [/CalRGB << /WhitePoint [0.9505 1 1.089] >>] /CS9 [/CalGray << /WhitePoint [0.9505 1 1.089] >>] >> >>';
    final (pdf, _) = rewrite(objects);
    final cs = (pdf.doc.getObject(10)! as PdfDict)['ColorSpace']! as PdfDict;
    expect(cs.keys, containsAll(['DefaultRGB', 'CS9']));
    expect(pdf.doc.getObject(12), isNull, reason: 'silinen sayfanın resmi yine gider');
  });

  test('kendi kaynağı olmayan görünüm (/AP) akışı sayfanın kaynaklarını kullanır', () {
    final objects = fixture(pageContent: '0 g 0 0 1 1 re f')
      ..[3] = '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 400] /Contents 4 0 R /Resources 10 0 R /Annots [30 0 R] >>'
      ..[30] = '<< /Type /Annot /Subtype /Stamp /Rect [0 0 100 100] /P 3 0 R /AP << /N 31 0 R >> >>'
      ..[31] = stream('q 100 0 0 100 0 0 cm /ImA Do Q', extra: '/Type /XObject /Subtype /Form /BBox [0 0 100 100]');
    final (pdf, _) = rewrite(objects);
    expect(pdf.doc.getObject(11), isNotNull, reason: 'görünüm akışının kullandığı resim');
    expect(pdf.doc.getObject(12), isNull);
  });

  test('kendi kaynağında kategorisi olmayan form sayfanın kaynağına döner', () {
    final objects = fixture(pageContent: '/Fm0 Do')
      ..[10] = '<< /XObject << /Fm0 20 0 R /ImA 11 0 R /ImB 12 0 R >> >>'
      ..[20] = stream('q 100 0 0 100 0 0 cm /ImA Do Q', extra: '/Type /XObject /Subtype /Form /BBox [0 0 400 400] /Resources << /ProcSet [/PDF] >>');
    final (pdf, _) = rewrite(objects);
    expect(pdf.doc.getObject(11), isNotNull, reason: 'formun sayfadan kullandığı resim');
    expect(pdf.doc.getObject(12), isNull);
  });

  test('sayfası bilinmeyen, kaynaksız görünüm akışı varsa hiçbir şey budanmaz', () {
    final objects = fixture()
      ..[1] = '<< /Type /Catalog /Pages 2 0 R /AcroForm << /Fields [30 0 R] >> >>'
      ..[3] = '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 400] /Contents 4 0 R /Resources 10 0 R /Annots [30 0 R] >>'
      ..[30] = '<< /Type /Annot /Subtype /Popup /Rect [0 0 10 10] /Parent 32 0 R /AP << /N 31 0 R >> >>'
      ..[31] = stream('/ImB Do', extra: '/Type /XObject /Subtype /Form /BBox [0 0 10 10]');
    // 30 sayfanın /Annots'unda; ama /P yok — yine de sayfa /Annots'tan bilinir, ImB korunur.
    final (pdf, _) = rewrite(objects);
    expect(pdf.doc.getObject(12), isNotNull);
  });

  group('içerik tarayıcı', () {
    ContentUsage scan(String content) {
      final usage = ContentUsage();
      scanContentStream(Uint8List.fromList(content.codeUnits), usage);
      return usage;
    }

    test('operatörlere göre kategoriler', () {
      final u = scan(
        '/GS1 gs /CS0 cs /DeviceRGB CS 0.5 g /P1 scn /Sh1 sh '
        'BT /F1 12 Tf [(a) -10 (b)] TJ ET /OC /MC0 BDC EMC /Span << /MCID 3 >> BDC EMC /Fm#201 Do',
      );
      expect(u.of('ExtGState'), {'GS1'});
      expect(u.of('ColorSpace'), {'CS0'});
      expect(u.of('Pattern'), {'P1'});
      expect(u.of('Shading'), {'Sh1'});
      expect(u.of('Font'), {'F1'});
      expect(u.of('Properties'), {'MC0'});
      expect(u.of('XObject'), {'Fm 1'});
    });

    test('satır içi resim: ikili veri atlanır, renk uzayı adı kaydedilir', () {
      final u = scan('BI /W 2 /H 1 /CS /CSX /BPC 8 ID ${String.fromCharCodes([0x44, 0x6F, 0xFF])} EI /Im1 Do');
      expect(u.of('ColorSpace'), {'CSX'});
      expect(u.of('XObject'), {'Im1'});
    });

    test('dizelerdeki operatör benzeri metin yanıltmaz; bozuk sözdizimi hata verir', () {
      expect(scan('BT (/Fake Do) Tj ET').of('XObject'), isEmpty);
      expect(() => scan('BT (kapanmayan dize Tj'), throwsA(isA<ContentScanException>()));
    });
  });
}
