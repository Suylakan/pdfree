import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_gc.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_objects.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_parser.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_writer.dart';

Object _roundTrip(Object value, [PdfSerializer? serializer]) {
  final bytes = (serializer ?? PdfSerializer()).serialize(value);
  final parser = PdfParser(MemoryByteSource(bytes));
  final parsed = parser.parseObject();
  parser.skipWhitespace();
  expect(parser.pos, bytes.length, reason: 'tüm çıktı tek nesne olarak okunmalı: ${String.fromCharCodes(bytes)}');
  return parsed;
}

/// Derin eşitlik (PdfDict için anahtar/değer).
void _expectSame(Object? actual, Object? expected) {
  if (expected is PdfDict) {
    expect(actual, isA<PdfDict>());
    final a = actual! as PdfDict;
    expect(a.keys.toSet(), expected.keys.toSet());
    for (final k in expected.keys) {
      _expectSame(a[k], expected[k]);
    }
  } else if (expected is List) {
    expect(actual, isA<List>());
    final a = actual! as List;
    expect(a.length, expected.length);
    for (var i = 0; i < a.length; i++) {
      _expectSame(a[i], expected[i]);
    }
  } else if (expected is double) {
    expect((actual! as num).toDouble(), closeTo(expected, 1e-9));
  } else {
    expect(actual, expected);
  }
}

void main() {
  test('yazıcı → ayrıştırıcı gidiş-dönüş', () {
    final binary = Uint8List.fromList(List.generate(256, (i) => i));
    final value = PdfDict({
      'Type': const PdfName('Test'),
      'Odd Name/#()<>[]{}%': const PdfName('A B#Cé\u0001'),
      'Empty': const PdfName(''),
      'Int': -42,
      'Big': 9007199254740991,
      'Real': 3.14159,
      'Small': 0.0000001,
      'NegReal': -0.5,
      'WholeReal': 2.0,
      'Bools': [true, false, PdfNull.instance],
      'Text': PdfString.latin1('Merhaba (dünya) \\ yeni\nsatır\r\t'),
      'Binary': PdfString(binary),
      'Hex': PdfString.latin1('abc', hex: true),
      'EmptyStr': PdfString(Uint8List(0)),
      'Ref': const PdfRef(12, 3),
      'Nested': [
        [1, 2, PdfDict({'K': const PdfRef(1, 0)})],
        PdfDict(),
        <Object>[],
      ],
    });
    _expectSame(_roundTrip(value), value);
  });

  test('gerçel sayılar üssüz ve kırpılmış yazılır', () {
    expect(PdfSerializer.formatReal(1.0), '1');
    expect(PdfSerializer.formatReal(-0.0), '0');
    expect(PdfSerializer.formatReal(0.5), '0.5');
    expect(PdfSerializer.formatReal(-12.25), '-12.25');
    expect(PdfSerializer.formatReal(1e-7), '0.0000001');
    expect(PdfSerializer.formatReal(1e-12), '0');
    expect(PdfSerializer.formatReal(123456.789), '123456.789');
    expect(PdfSerializer.formatReal(1e20), '100000000000000000000');
    expect(PdfSerializer.formatReal(0.1 + 0.2), '0.3');
    expect(PdfSerializer.formatReal(double.nan), '0');
    for (final v in [1e-7, 1e20, 123.456, -0.001]) {
      expect(PdfSerializer.formatReal(v), isNot(contains('e')));
    }
  });

  test('adlar: sınırlayıcı, boşluk, # ve 8 bit baytlar #xx olur', () {
    final out = PdfSerializer().serialize(const PdfName('a b#(c)ÿ/'));
    expect(String.fromCharCodes(out), '/a#20b#23#28c#29#FF#2F');
  });

  test('dizeler: yazdırılabilir → düz (kaçışlı), ikili → onaltılık', () {
    expect(String.fromCharCodes(PdfSerializer().serialize(PdfString.latin1('a(b)\\c'))), r'(a\(b\)\\c)');
    expect(String.fromCharCodes(PdfSerializer().serialize(PdfString(Uint8List.fromList([0xFE, 0xFF, 0, 0x41])))), '<FEFF0041>');
  });

  test('ölü başvuru kuralları: dizide çıkar / null, sözlükte anahtar silinir', () {
    RefAction action(PdfRef r) => switch (r.num) {
          1 => RefAction.remove, // ölü açıklama
          2 => RefAction.nullify, // ölü sayfa
          _ => RefAction.keep,
        };
    final s = PdfSerializer(refAction: action, genOf: (n) => n == 3 ? 7 : 0);
    final out = String.fromCharCodes(s.serialize(PdfDict({
      'Annots': [const PdfRef(1, 0), const PdfRef(3, 0)],
      'Dest': [const PdfRef(2, 0), const PdfName('XYZ'), 0, 0, 0],
      'P': const PdfRef(2, 0),
      'Popup': const PdfRef(1, 0),
      'Keep': const PdfRef(3, 0),
    })));
    expect(out, '<</Annots [3 7 R] /Dest [null /XYZ 0 0 0] /Keep 3 7 R>>');
  });

  test('şifreleme kancası: tüm dizeler şifrelenip onaltılık yazılır', () {
    final s = PdfSerializer(encryptString: (b) => Uint8List.fromList(b.reversed.toList()));
    expect(String.fromCharCodes(s.serialize([PdfString.latin1('AB')])), '[<4241>]');
  });
}
