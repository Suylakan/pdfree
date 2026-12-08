import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_document.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_objects.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_parser.dart';

import 'raw_pdf_builder.dart';

Uint8List _b(String s) => Uint8List.fromList(s.codeUnits.map((c) => c & 0xFF).toList());

Object _parse(String s) => PdfParser(MemoryByteSource(_b(s))).parseObject();

String _str(Object o) => (o as PdfString).latin1;

void main() {
  group('sözcük çözümleyici / ayrıştırıcı', () {
    test('temel türler', () {
      expect(_parse('null'), PdfNull.instance);
      expect(_parse('true'), true);
      expect(_parse(' false '), false);
      expect(_parse('42'), 42);
      expect(_parse('-17'), -17);
      expect(_parse('+5'), 5);
      expect(_parse('3.25'), 3.25);
      expect(_parse('-.5'), -0.5);
      expect(_parse('.75'), 0.75);
      expect(_parse('6.'), 6.0);
      expect(_parse('--3'), 3); // hoşgörü: çift işaret
      expect(_parse('99999999999999999999'), isA<double>()); // taşma → gerçel
    });

    test('adlar ve #xx kaçışları', () {
      expect(_parse('/Type'), const PdfName('Type'));
      expect(_parse('/A#20B'), const PdfName('A B'));
      expect(_parse('/#23x'), const PdfName('#x'));
      expect(_parse('/Lime#20Green'), const PdfName('Lime Green'));
      expect(_parse('/A#zz'), const PdfName('A#zz')); // geçersiz kaçış olduğu gibi
      expect(_parse('/'), const PdfName('')); // boş ad geçerlidir
      expect(_parse('/a/b'), const PdfName('a')); // sınırlayıcıda biter
      expect(_parse('/TÇ'), const PdfName('TÇ')); // 8 bit bayt
    });

    test('düz dizeler: iç içe parantez, kaçışlar, sekizlik, satır devamı', () {
      expect(_str(_parse('(a(b)c)')), 'a(b)c');
      expect(_str(_parse(r'(\n\r\t\b\f\(\)\\)')), '\n\r\t\b\f()\\');
      expect(_str(_parse(r'(\101\1012\7\0053)')), 'A' 'A2' '\x07' '\x05' '3');
      expect(_str(_parse('(ab\\\ncd)')), 'abcd'); // LF devamı
      expect(_str(_parse('(ab\\\r\ncd)')), 'abcd'); // CRLF devamı
      expect(_str(_parse('(x\r\ny\rz\nw)')), 'x\ny\nz\nw'); // kaçışsız EOL → \n
      expect(_str(_parse(r'(\q)')), 'q'); // tanımsız kaçış: karakterin kendisi
      expect(_str(_parse('()')), '');
      expect(_str(_parse('(%not a comment)')), '%not a comment'); // dize içinde % yorum değildir
    });

    test('onaltılık dizeler: boşluk, tek hane', () {
      expect(_str(_parse('<48 65 6C6C\n6F>')), 'Hello');
      expect((_parse('<414>') as PdfString).bytes, [0x41, 0x40]);
      expect((_parse('<>') as PdfString).bytes, isEmpty);
      expect((_parse('<aBcD>') as PdfString).bytes, [0xAB, 0xCD]);
      expect((_parse('<41>') as PdfString).hex, isTrue);
    });

    test('diziler, sözlükler, başvurular, yorumlar', () {
      final arr = _parse('[1 0 R 2 0 R 3 /N (s) [4 5] << /K 6 >>]') as List;
      expect(arr[0], const PdfRef(1, 0));
      expect(arr[1], const PdfRef(2, 0));
      expect(arr[2], 3);
      expect(arr[3], const PdfName('N'));
      expect(arr[5], [4, 5]);
      expect((arr[6] as PdfDict)['K'], 6);
      expect(_parse('[1 2 3]'), [1, 2, 3]); // başvuru değil
      expect(_parse('[1 2]'), [1, 2]);
      expect(_parse('[12 0 R]'), [const PdfRef(12, 0)]);
      expect(_parse('[5 0 % yorum\n R]'), [const PdfRef(5, 0)]);
      // "Rx" başvuru değil, tanımsız anahtar sözcük → hata.
      expect(() => _parse('[1 0 Rx]'), throwsA(isA<PdfFormatException>()));
    });

    test('sözlük: yorum, null değer düşer, iç içe', () {
      final d = _parse('<< /A 1 % yorum >> değil\n /B [true false null] /C null /D << /E /F >> /G 7 0 R >>') as PdfDict;
      expect(d['A'], 1);
      expect(d['B'], [true, false, PdfNull.instance]);
      expect(d.containsKey('C'), isFalse);
      expect((d['D'] as PdfDict)['E'], const PdfName('F'));
      expect(d['G'], const PdfRef(7, 0));
      final tight = _parse('<</Type/Page/Kids[1 0 R]/N 5>>') as PdfDict;
      expect(tight['Type'], const PdfName('Page'));
      expect(tight['Kids'], [const PdfRef(1, 0)]);
      expect(tight['N'], 5);
    });

    test('bozuk girdide PdfFormatException', () {
      expect(() => _parse('(kapanmamış'), throwsA(isA<PdfFormatException>()));
      expect(() => _parse('<41 4G>'), throwsA(isA<PdfFormatException>()));
      expect(() => _parse('[1 2'), throwsA(isA<PdfFormatException>()));
      expect(() => _parse('<< /A 1'), throwsA(isA<PdfFormatException>()));
      expect(() => _parse('<< 1 2 >>'), throwsA(isA<PdfFormatException>()));
      expect(() => _parse('endobj'), throwsA(isA<PdfFormatException>()));
      expect(() => _parse(''), throwsA(isA<PdfFormatException>()));
      expect(() => _parse(')'), throwsA(isA<PdfFormatException>()));
    });
  });

  group('dolaylı nesneler ve akışlar', () {
    test('doğrudan /Length', () {
      final src = MemoryByteSource(_b('7 0 obj\n<< /Length 5 >>\nstream\r\nhello\r\nendstream\nendobj\n'));
      final parsed = PdfParser(src).parseIndirect();
      expect(parsed.num, 7);
      final s = parsed.value as PdfStream;
      expect(String.fromCharCodes(src.read(s.offset, s.length)), 'hello');
    });

    test('yanlış /Length → endstream aranır', () {
      final src = MemoryByteSource(_b('1 0 obj<</Length 99>>stream\nabc def\nendstream endobj'));
      final s = PdfParser(src).parseIndirect().value as PdfStream;
      expect(String.fromCharCodes(src.read(s.offset, s.length)), 'abc def');
    });

    test('dolaylı /Length çözülür', () {
      final src = MemoryByteSource(_b('1 0 obj<</Length 2 0 R>>stream\n0123456789endstream\nendobj'));
      final s = PdfParser(src).parseIndirect(resolveLength: (v) => v == const PdfRef(2, 0) ? 10 : null).value as PdfStream;
      expect(s.length, 10);
    });

    test('nesne değeri olarak başvuru ve endobj eksikliği', () {
      final parsed = PdfParser(MemoryByteSource(_b('3 0 obj 4 0 R endobj'))).parseIndirect();
      expect(parsed.value, const PdfRef(4, 0));
      final noEnd = PdfParser(MemoryByteSource(_b('3 0 obj (x)'))).parseIndirect();
      expect(_str(noEnd.value), 'x');
    });
  });

  group('xref ve doğrusal tarama', () {
    test('klasik xref okunur, eksik nesne null', () {
      final doc = PdfInputDocument.fromSource(MemoryByteSource(buildRawPdf(simpleDocument())));
      expect(doc.usedFallbackScan, isFalse);
      expect(doc.version, '1.4');
      expect(doc.inUseCount, 5);
      expect(doc.resolveDict(doc.trailer['Root'])?.nameOf('Type'), 'Catalog');
      expect(doc.getObject(99), isNull);
      expect(doc.getObject(0), isNull);
    });

    test('bozuk ofsetler → tarama ile kurtarılır', () {
      final doc = PdfInputDocument.fromSource(MemoryByteSource(buildRawPdf(simpleDocument(), corruptOffsets: true)));
      expect(doc.usedFallbackScan, isTrue);
      expect(doc.resolveDict(doc.trailer['Root'])?.nameOf('Type'), 'Catalog');
      final content = doc.getObject(4) as PdfStream;
      expect(String.fromCharCodes(doc.readRaw(content)), contains('(Hello) Tj'));
    });

    test('xref hiç yoksa tarama + son tanım kazanır', () {
      final bytes = buildRawPdf({...simpleDocument(), 6: '(eski)'}, omitXref: true);
      final extra = _b('6 0 obj\n(yeni)\nendobj\ntrailer\n<< /Root 1 0 R >>\n%%EOF\n');
      final doc = PdfInputDocument.fromSource(MemoryByteSource(Uint8List.fromList([...bytes, ...extra])));
      expect(doc.usedFallbackScan, isTrue);
      expect(_str(doc.getObject(6)!), 'yeni');
    });

    test('akış içindeki "obj" metni taramayı şaşırtmaz', () {
      const tricky = '9 0 obj (sahte) endobj';
      final docBytes = buildRawPdf({
        ...simpleDocument(),
        6: '<< /Length ${tricky.length} >>\nstream\n$tricky\nendstream',
      }, omitXref: true);
      final withTrailer = Uint8List.fromList([...docBytes, ..._b('trailer\n<< /Root 1 0 R >>\n')]);
      final doc = PdfInputDocument.fromSource(MemoryByteSource(withTrailer));
      expect(doc.getObject(9), isNull);
      expect(doc.getObject(6), isA<PdfStream>());
    });

    test('trailer /Encrypt → hata', () {
      final bytes = buildRawPdf(
        {...simpleDocument(), 6: '<< /Filter /Standard /V 2 /R 3 >>'},
        trailer: '/Root 1 0 R /Encrypt 6 0 R',
      );
      expect(() => PdfInputDocument.fromSource(MemoryByteSource(bytes)), throwsA(isA<PdfFormatException>()));
    });

    test('PDF olmayan dosya → hata', () {
      expect(
        () => PdfInputDocument.fromSource(MemoryByteSource(_b('merhaba dünya, bu bir PDF değil'))),
        throwsA(isA<PdfFormatException>()),
      );
    });

    test('xref akışı + nesne akışı (ObjStm) okunur', () {
      final bytes = _xrefStreamPdf();
      final doc = PdfInputDocument.fromSource(MemoryByteSource(bytes));
      expect(doc.usedFallbackScan, isFalse);
      final catalog = doc.resolveDict(doc.trailer['Root'])!;
      expect(catalog.nameOf('Type'), 'Catalog');
      final pages = doc.resolveDict(catalog['Pages'])!;
      expect(pages['Count'], 1);
    });
  });
}

/// ObjStm içinde katalog + sayfalar, xref akışıyla (öngörücüsüz) küçük bir PDF.
Uint8List _xrefStreamPdf() {
  final out = BytesBuilder();
  void add(String s) => out.add(_b(s));
  add('%PDF-1.5\n');
  // 1, 2 ObjStm (5) içinde; 3 sayfa, 4 içerik doğrudan.
  final body1 = '<< /Type /Catalog /Pages 2 0 R >>'.padRight(40);
  const body2 = '<< /Type /Pages /Kids [3 0 R] /Count 1 >>';
  const objs = '1 0 2 40 ';
  final objStmData = '$objs$body1$body2';
  final o3 = out.length;
  add('3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 10 10] /Contents 4 0 R >>\nendobj\n');
  final o4 = out.length;
  add('4 0 obj\n<< /Length 0 >>\nstream\n\nendstream\nendobj\n');
  final o5 = out.length;
  add('5 0 obj\n<< /Type /ObjStm /N 2 /First ${objs.length} /Length ${objStmData.length} >>\nstream\n$objStmData\nendstream\nendobj\n');
  final o6 = out.length;
  // xref akışı: W [1 4 2], 0..6
  final rows = BytesBuilder();
  void row(int t, int f2, int f3) {
    rows.add([t, (f2 >> 24) & 0xFF, (f2 >> 16) & 0xFF, (f2 >> 8) & 0xFF, f2 & 0xFF, (f3 >> 8) & 0xFF, f3 & 0xFF]);
  }

  row(0, 0, 65535);
  row(2, 5, 0);
  row(2, 5, 1);
  row(1, o3, 0);
  row(1, o4, 0);
  row(1, o5, 0);
  row(1, o6, 0);
  final data = rows.takeBytes();
  add('6 0 obj\n<< /Type /XRef /Size 7 /W [1 4 2] /Root 1 0 R /Length ${data.length} >>\nstream\n');
  out.add(data);
  add('\nendstream\nendobj\nstartxref\n$o6\n%%EOF\n');
  return out.takeBytes();
}
