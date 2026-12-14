import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_objects.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_rewriter.dart';

import 'raw_pdf_builder.dart';

/// Çöp toplayıcı gizlilik bulgularının regresyon testleri.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('pdfree_gcfix_'));
  tearDown(() => dir.deleteSync(recursive: true));

  ParsedPdf rewrite(Map<int, String> objects) {
    final input = File('${dir.path}/in.pdf')..writeAsBytesSync(buildRawPdf(objects));
    final output = File('${dir.path}/out.pdf')..createSync();
    rewritePdfSync(inputPath: input.path, outputPath: output.path);
    final parsed = ParsedPdf.file(output.path);
    addTearDown(parsed.close);
    return parsed;
  }

  String rawOut() => String.fromCharCodes(File('${dir.path}/out.pdf').readAsBytesSync());

  /// 1 katalog, 2 sayfalar (yalnızca 3 canlı), 3 canlı sayfa, 4 içerik; 20 = silinmiş sayfa (ağaçta değil).
  Map<int, String> base({required String annots, required String acroForm, String catalogExtra = ''}) => {
    1: '<< /Type /Catalog /Pages 2 0 R /AcroForm $acroForm $catalogExtra >>',
    2: '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    3: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Annots $annots >>',
    4: '<< /Length 0 >>\nstream\n\nendstream',
    20: '<< /Type /Page /MediaBox [0 0 612 792] >>',
  };

  test('aynı widget /Fields\'ta iki kez listelense de ebeveyn alan (ve değeri) ölü sayılır', () {
    final pdf = rewrite({
      ...base(annots: '[]', acroForm: '<< /Fields [5 0 R 6 0 R] >>'),
      // 5: silinen sayfadaki widget (canlı sayfanın /Annots'unda yok)
      5: '<< /Type /Annot /Subtype /Widget /Rect [0 0 10 10] /P 20 0 R /Parent 6 0 R >>',
      6: '<< /FT /Tx /T (tckimlik) /V (12345678901) /Kids [5 0 R] >>',
    });
    expect(rawOut(), isNot(contains('12345678901')));
    expect(pdf.doc.getObject(6), isNull);
  });

  test('düğme alanında ölü widget çıkarılınca /Opt da aynı sırayla kısalır', () {
    final pdf = rewrite({
      ...base(annots: '[7 0 R 9 0 R]', acroForm: '<< /Fields [6 0 R] >>'),
      6: '<< /FT /Btn /Ff 49152 /T (secim) /Kids [7 0 R 8 0 R 9 0 R] /Opt [(Evet) (Hayir) (Belki)] >>',
      7: '<< /Type /Annot /Subtype /Widget /Rect [0 0 10 10] /P 3 0 R /Parent 6 0 R /AS /Off >>',
      8: '<< /Type /Annot /Subtype /Widget /Rect [0 0 10 10] /P 20 0 R /Parent 6 0 R /AS /Off >>',
      9: '<< /Type /Annot /Subtype /Widget /Rect [0 0 10 10] /P 3 0 R /Parent 6 0 R /AS /Off >>',
    });
    final field = pdf.doc.getObject(6)! as PdfDict;
    expect((field['Kids']! as List).map((r) => (r as PdfRef).num), [7, 9]);
    expect((field['Opt']! as List).map((s) => (s as PdfString).latin1), ['Evet', 'Belki']);
  });

  test('karma AcroForm + XFA: XFA ve NeedsRendering kaldırılır', () {
    final pdf = rewrite({
      ...base(
        annots: '[5 0 R]',
        acroForm: '<< /Fields [5 0 R] /XFA [(datasets) 10 0 R] >>',
        catalogExtra: '/NeedsRendering true',
      ),
      5: '<< /Type /Annot /Subtype /Widget /FT /Tx /T (ad) /Rect [0 0 10 10] /P 3 0 R >>',
      10: '<< /Length 22 >>\nstream\n<xfa>ESKIDEGER</xfa>  \nendstream',
    });
    final catalog = pdf.doc.resolveDict(pdf.doc.trailer['Root'])!;
    expect(catalog.containsKey('NeedsRendering'), isFalse);
    expect(pdf.doc.resolveDict(catalog['AcroForm'])!.containsKey('XFA'), isFalse);
    expect(rawOut(), isNot(contains('ESKIDEGER')));
  });

  test('saf XFA (alan listesi boş) olduğu gibi kalır', () {
    final pdf = rewrite({
      ...base(annots: '[]', acroForm: '<< /Fields [] /XFA 10 0 R >>'),
      10: '<< /Length 11 >>\nstream\n<xfa></xfa>\nendstream',
    });
    final catalog = pdf.doc.resolveDict(pdf.doc.trailer['Root'])!;
    expect(pdf.doc.resolveDict(catalog['AcroForm'])!.containsKey('XFA'), isTrue);
  });
}
