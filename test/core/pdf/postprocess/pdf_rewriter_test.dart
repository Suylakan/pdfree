import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_objects.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_rewriter.dart';

import 'raw_pdf_builder.dart';

/// Ölü nesne budamanın tüm kurallarını içeren elle yazılmış belge.
///
/// Sayfa 6 silinmiş (nesne yok), 8 ise sayfa ağacında olmayan bir sayfa sözlüğü.
Map<int, String> _graveyard() {
  final live = 'BT /F1 12 Tf 72 712 Td (LIVEMARKER) Tj ET\n' * 40;
  const dead = 'BT /F1 12 Tf 72 712 Td (DEADMARKER) Tj ET';
  const xmp = '<?xpacket begin="" id="W5M0MpCehiHzreSzNTczkc9d"?><x:xmpmeta xmlns:x="adobe:ns:meta/"></x:xmpmeta>'
      '                                                                                                    '
      '<?xpacket end="w"?>';
  return {
    1: '<< /Type /Catalog /Pages 2 0 R /Outlines 20 0 R /Metadata 60 0 R '
        '/AcroForm << /Fields [30 0 R 31 0 R 32 0 R 36 0 R] /CO [31 0 R 30 0 R] >> '
        '/Names << /Dests 40 0 R >> /Dests 41 0 R /StructTreeRoot 50 0 R >>',
    2: '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    3: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R '
        '/Resources << /Font << /F1 9 0 R >> >> /Annots [10 0 R 30 0 R 37 0 R] >>',
    4: '<< /Length 5 0 R >>\nstream\n$live\nendstream',
    5: '${live.length}',
    7: '<< /Length ${dead.length} >>\nstream\n$dead\nendstream',
    8: '<< /Type /Page /Parent 2 0 R /Contents 7 0 R /MediaBox [0 0 612 792] >>',
    9: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    10: '<< /Type /Annot /Subtype /Link /Rect [0 0 10 10] /P 3 0 R /Dest [3 0 R /Fit] >>',
    11: '<< /Type /Annot /Subtype /Text /Rect [0 0 10 10] /P 6 0 R /Contents (DEADMARKER note) >>',
    // Outlines: A (canlı), B (ölü), C (adlı → ölü), D (ölü ama canlı çocuğu var), E (çözülemeyen ad)
    20: '<< /Type /Outlines /First 21 0 R /Last 26 0 R /Count 6 >>',
    21: '<< /Title (A) /Parent 20 0 R /Next 22 0 R /Dest [3 0 R /Fit] >>',
    22: '<< /Title (B DEADMARKER) /Parent 20 0 R /Prev 21 0 R /Next 23 0 R /Dest [6 0 R /Fit] >>',
    23: '<< /Title (C) /Parent 20 0 R /Prev 22 0 R /Next 24 0 R /A << /S /GoTo /D (deadName) >> >>',
    24: '<< /Title (D) /Parent 20 0 R /Prev 23 0 R /Next 26 0 R /Dest [8 0 R /Fit] '
        '/First 25 0 R /Last 27 0 R /Count -2 >>',
    25: '<< /Title (D1) /Parent 24 0 R /Next 27 0 R /Dest /namedLive >>',
    27: '<< /Title (D2) /Parent 24 0 R /Prev 25 0 R /Dest [6 0 R /XYZ 0 0 0] >>',
    26: '<< /Title (E) /Parent 20 0 R /Prev 24 0 R /Dest /unknownName >>',
    // Form: 30 canlı widget; 31 silinen sayfanın widget'ı; 32'nin tüm çocukları ölü; 36'nın biri canlı.
    30: '<< /FT /Tx /T (canli) /V (LIVEVALUE) /Subtype /Widget /Rect [0 0 50 10] /P 3 0 R >>',
    31: '<< /FT /Tx /T (olu) /V (DEADMARKER value) /Subtype /Widget /Rect [0 0 50 10] /P 6 0 R >>',
    32: '<< /FT /Btn /T (grup) /Kids [33 0 R 34 0 R] >>',
    33: '<< /Parent 32 0 R /Subtype /Widget /Rect [0 0 5 5] /P 6 0 R >>',
    34: '<< /Parent 32 0 R /Subtype /Widget /Rect [0 0 5 5] /P 6 0 R /MK << /CA (DEADMARKER) >> >>',
    36: '<< /FT /Btn /T (karisik) /Kids [37 0 R 38 0 R] >>',
    37: '<< /Parent 36 0 R /Subtype /Widget /Rect [0 0 5 5] /P 3 0 R >>',
    38: '<< /Parent 36 0 R /Subtype /Widget /Rect [0 0 5 5] /P 6 0 R >>',
    40: '<< /Names [(deadName) [6 0 R /XYZ 0 0 0] (liveName) [3 0 R /Fit]] >>',
    41: '<< /namedLive [3 0 R /Fit] >>',
    50: '<< /Type /StructTreeRoot /K [51 0 R] >>',
    51: '<< /Type /StructElem /S /P /P 50 0 R /Pg 8 0 R /K [<< /Type /OBJR /Obj 11 0 R /Pg 6 0 R >> 0] >>',
    60: '<< /Type /Metadata /Subtype /XML /Length ${xmp.length} >>\nstream\n$xmp\nendstream',
    61: '<< /Title (Baslik) /Producer (test) >>',
    // Sahipsiz: eski xref akışı gibi ulaşılamayan nesne.
    70: '<< /Type /XRef /Size 3 /W [1 2 1] /Length 0 >>\nstream\n\nendstream',
  };
}

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('pdfree_rewriter_'));
  tearDown(() => dir.deleteSync(recursive: true));

  String input(Map<int, String> objects, {String trailer = '/Root 1 0 R /Info 61 0 R', bool corrupt = false}) =>
      writeTemp(dir, 'in.pdf', buildRawPdf(objects, trailer: trailer, corruptOffsets: corrupt));

  test('ölü sayfa, açıklama, alan ve yer imleri budanır', () {
    final inPath = input(_graveyard());
    final outPath = '${dir.path}/out.pdf';
    File(outPath).createSync(); // çağıran boş dosya ayırmış olabilir
    final result = rewritePdfSync(inputPath: inPath, outputPath: outPath);
    final pdf = ParsedPdf.file(outPath);
    addTearDown(pdf.close);

    // Atılanlar: içerik/sayfa (7, 8), ölü açıklama/widget/alanlar, budanan yer imleri, uzunluk nesnesi, sahipsiz xref.
    final kept = pdf.numbers.toSet();
    for (final n in [5, 7, 8, 11, 22, 23, 27, 31, 32, 33, 34, 38, 70]) {
      expect(kept, isNot(contains(n)), reason: 'nesne $n atılmalı');
    }
    for (final n in [1, 2, 3, 4, 9, 10, 20, 21, 24, 25, 26, 30, 36, 37, 40, 41, 50, 51, 60, 61]) {
      expect(kept, contains(n), reason: 'nesne $n korunmalı');
    }
    expect(result.objectsDropped, 13);
    expect(result.imagesRecompressed, 0);
    expect(result.outputBytes, File(outPath).lengthSync());
    expect(result.inputBytes, File(inPath).lengthSync());

    final catalog = pdf[1]! as PdfDict;
    final acro = catalog['AcroForm']! as PdfDict;
    expect(acro['Fields'], [const PdfRef(30, 0), const PdfRef(36, 0)]);
    expect(acro['CO'], [const PdfRef(30, 0)]);
    expect((pdf[36]! as PdfDict)['Kids'], [const PdfRef(37, 0)]);
    expect((pdf[3]! as PdfDict)['Annots'], [const PdfRef(10, 0), const PdfRef(30, 0), const PdfRef(37, 0)]);

    // Yer imleri: A, D (kapalı, tek çocuk D1), E kalır.
    final outlines = pdf[20]! as PdfDict;
    expect(outlines['First'], const PdfRef(21, 0));
    expect(outlines['Last'], const PdfRef(26, 0));
    expect(outlines['Count'], 3);
    final a = pdf[21]! as PdfDict;
    final d = pdf[24]! as PdfDict;
    final e = pdf[26]! as PdfDict;
    expect(a['Next'], const PdfRef(24, 0));
    expect(a.containsKey('Prev'), isFalse);
    expect(d['Prev'], const PdfRef(21, 0));
    expect(d['Next'], const PdfRef(26, 0));
    expect(d['First'], const PdfRef(25, 0));
    expect(d['Last'], const PdfRef(25, 0));
    expect(d['Count'], -1);
    expect(d['Dest'], [PdfNull.instance, const PdfName('Fit')]); // ölü sayfa → null
    expect(e['Prev'], const PdfRef(24, 0));
    expect(e.containsKey('Next'), isFalse);
    final d1 = pdf[25]! as PdfDict;
    expect(d1.containsKey('Next'), isFalse);

    // Ad ağacı çiftleri yapısal olarak geçerli kalır.
    final names = (pdf[40]! as PdfDict)['Names']! as List;
    expect(names.length, 4);
    expect(names[1], [PdfNull.instance, const PdfName('XYZ'), 0, 0, 0]);

    // Yapı ağacı: ölü sayfa/açıklama anahtarları silinir.
    final elem = pdf[51]! as PdfDict;
    expect(elem.containsKey('Pg'), isFalse);
    final objr = (elem['K']! as List).first as PdfDict;
    expect(objr.containsKey('Obj'), isFalse);
    expect(objr.containsKey('Pg'), isFalse);

    // Kayıpsız sıkıştırma: filtresiz içerik Flate olur, XMP olduğu gibi kalır.
    final content = pdf[4]! as PdfStream;
    expect(content.dict.nameOf('Filter'), 'FlateDecode');
    expect(content.dict['Length'], isA<int>());
    expect(content.length, lessThan(40 * 40));
    expect(String.fromCharCodes(pdf.streamData(content)), contains('(LIVEMARKER) Tj'));
    final xmp = pdf[60]! as PdfStream;
    expect(xmp.dict.containsKey('Filter'), isFalse);

    // Silinen sayfanın hiçbir izi kalmaz (ham dosya + açılmış akışlar).
    expect(String.fromCharCodes(File(outPath).readAsBytesSync()), isNot(contains('DEADMARKER')));
    expect(pdf.allText(), isNot(contains('DEADMARKER')));
    expect(pdf.allText(), contains('LIVEVALUE'));

    // Trailer
    expect(pdf.doc.trailer['Root'], const PdfRef(1, 0));
    expect(pdf.doc.trailer['Info'], const PdfRef(61, 0));
    expect(pdf.doc.trailer['Size'], 62);
    expect(pdf.doc.trailer['ID'], isA<List>().having((l) => l.length, 'length', 2));
    expect(pdf.doc.usedFallbackScan, isFalse, reason: 'çıktının xref tablosu geçerli olmalı');
  });

  test('xref tablosu: tam 20 baytlık kayıtlar, serbest liste bağlı', () {
    final outPath = '${dir.path}/out.pdf';
    rewritePdfSync(inputPath: input(_graveyard()), outputPath: outPath);
    final text = String.fromCharCodes(File(outPath).readAsBytesSync());
    final xrefAt = text.lastIndexOf('\nxref\n') + 1;
    final startxref = int.parse(RegExp(r'startxref\n(\d+)\n%%EOF\n$').firstMatch(text)!.group(1)!);
    expect(startxref, xrefAt);
    final lines = text.substring(xrefAt).split('trailer').first;
    final entries = RegExp(r'(\d{10}) (\d{5}) ([nf])\r\n').allMatches(lines).toList();
    expect(entries.length, 62);
    expect(entries.first.group(0), startsWith('0000000005 65535 f')); // ilk serbest: 5
    // Her kullanılan kayıt gerçekten "N 0 obj"u gösterir.
    for (var n = 0; n < entries.length; n++) {
      if (entries[n].group(3) != 'n') continue;
      final off = int.parse(entries[n].group(1)!);
      expect(text.substring(off), startsWith('$n 0 obj'));
    }
    // Atılan nesne bir sonraki kuşakla serbest.
    expect(entries[7].group(0), startsWith('0000000008 00001 f'));
  });

  test('yeniden yazılmış dosya tekrar yazılabilir (kararlı)', () {
    final first = '${dir.path}/1.pdf';
    final second = '${dir.path}/2.pdf';
    rewritePdfSync(inputPath: input(_graveyard()), outputPath: first);
    final r2 = rewritePdfSync(inputPath: first, outputPath: second);
    expect(r2.objectsDropped, 0);
    final a = ParsedPdf.file(first);
    final b = ParsedPdf.file(second);
    addTearDown(a.close);
    addTearDown(b.close);
    expect(b.numbers.toSet(), a.numbers.toSet());
    expect(String.fromCharCodes(b.streamData(b[4]! as PdfStream)), String.fromCharCodes(a.streamData(a[4]! as PdfStream)));
  });

  test('bozuk xref ofsetleri → tarama ile yine yazılır', () {
    final outPath = '${dir.path}/out.pdf';
    rewritePdfSync(inputPath: input(_graveyard(), corrupt: true), outputPath: outPath);
    final pdf = ParsedPdf.file(outPath);
    addTearDown(pdf.close);
    expect(pdf.doc.usedFallbackScan, isFalse);
    expect(pdf.numbers.toSet(), containsAll([1, 2, 3, 4, 30, 36, 37]));
    expect(pdf.allText(), isNot(contains('DEADMARKER')));
  });

  test('şifreli çıktı: dizeler/akışlar düz metin değil; şifreli girdi reddedilir', () {
    final outPath = '${dir.path}/enc.pdf';
    rewritePdfSync(
      inputPath: input(_graveyard()),
      outputPath: outPath,
      options: const RewriteOptions(userPassword: 'parola'),
    );
    final raw = String.fromCharCodes(File(outPath).readAsBytesSync());
    expect(raw, startsWith('%PDF-1.7\n'));
    expect(raw, contains('/Encrypt'));
    expect(raw, contains('/AESV3'));
    expect(raw, contains('/ExtensionLevel 8'));
    for (final plain in ['LIVEMARKER', 'LIVEVALUE', 'Baslik', 'canli']) {
      expect(raw, isNot(contains(plain)));
    }
    expect(
      () => rewritePdfSync(inputPath: outPath, outputPath: '${dir.path}/again.pdf'),
      throwsA(isA<PdfRewriteException>()),
    );
  });

  test('boş parola şifrelemez', () {
    final outPath = '${dir.path}/plain.pdf';
    rewritePdfSync(inputPath: input(_graveyard()), outputPath: outPath, options: const RewriteOptions(userPassword: ''));
    expect(String.fromCharCodes(File(outPath).readAsBytesSync()), isNot(contains('/Encrypt')));
  });

  test('ilerleme 0..1 artan; hata durumunda çıktı boşaltılır', () {
    final values = <double>[];
    rewritePdfSync(inputPath: input(_graveyard()), outputPath: '${dir.path}/o.pdf', onProgress: values.add);
    expect(values.first, 0);
    expect(values.last, 1);
    for (var i = 1; i < values.length; i++) {
      expect(values[i], greaterThanOrEqualTo(values[i - 1]));
    }

    final bad = writeTemp(dir, 'bad.pdf', 'bu bir PDF değil'.codeUnits.map((c) => c & 0xFF).toList());
    expect(() => rewritePdfSync(inputPath: bad, outputPath: '${dir.path}/x.pdf'), throwsA(isA<PdfRewriteException>()));
    expect(() => rewritePdfSync(inputPath: bad, outputPath: bad), throwsA(isA<PdfRewriteException>()));
  });

  test('katalog eksikse hata (çöp yazılmaz)', () {
    final objects = _graveyard()..remove(1);
    final outPath = '${dir.path}/o.pdf';
    File(outPath).writeAsStringSync('');
    expect(() => rewritePdfSync(inputPath: input(objects), outputPath: outPath), throwsA(isA<PdfRewriteException>()));
    expect(File(outPath).lengthSync(), 0);
  });

  test('arka plan isolate: sonuç, ilerleme ve hata iletimi', () async {
    final values = <double>[];
    final result = await rewritePdf(
      inputPath: input(_graveyard()),
      outputPath: '${dir.path}/async.pdf',
      onProgress: values.add,
    );
    expect(result.objectsDropped, 13);
    expect(values, isNotEmpty);
    expect(values.last, 1);

    final bad = writeTemp(dir, 'bad.pdf', [1, 2, 3]);
    await expectLater(
      rewritePdf(inputPath: bad, outputPath: '${dir.path}/never.pdf'),
      throwsA(isA<PdfRewriteException>()),
    );
  });
}
