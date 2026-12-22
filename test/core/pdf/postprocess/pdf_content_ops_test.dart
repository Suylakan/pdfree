import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_content_ops.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_content_scan.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_filters.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_objects.dart';

Uint8List bytes(String s) => Uint8List.fromList(s.codeUnits);

List<ContentOp> read(String content) {
  final ops = <ContentOp>[];
  readContentOps(bytes(content), ops.add);
  return ops;
}

void main() {
  group('readContentOps', () {
    test('operatörler, işlenenler ve yerleri', () {
      const content = 'q 1 0 0 1 10 -2.5 cm\n/F1 12 Tf % yorum (Tj)\n[(A) -120 <4243>] TJ Q';
      final ops = read(content);
      expect(ops.map((o) => o.name), ['q', 'cm', 'Tf', 'TJ', 'Q']);
      expect(ops[1].number(5), -2.5);
      expect(ops[2].args, [const PdfName('F1'), 12.0]);
      final array = ops[3].args.single as List<Object>;
      expect((array[0] as PdfString).bytes, [0x41]);
      expect(array[1], -120.0);
      expect((array[2] as PdfString).bytes, [0x42, 0x43]);
      expect(content.substring(ops[3].start, ops[3].end), '[(A) -120 <4243>] TJ');
    });

    test('dize kaçışları ve iç içe parantez', () {
      final s = read(r'(a\(b\)(c)\101\n\\) Tj').single.args.single as PdfString;
      expect(String.fromCharCodes(s.bytes), 'a(b)(c)A\n\\');
    });

    test('satır içi resim tek operatör; içindeki bayt dizisi yorumlanmaz', () {
      final ops = read('BI /W 1 /H 1 /BPC 8 /CS /G ID \x00(\xFFTj EI Q (x) Tj');
      expect(ops.map((o) => o.name), ['BI', 'Q', 'Tj']);
    });

    test('işaretli içerik sözlüğü ve bozuk sayılar', () {
      final ops = read('/Span <</MCID 3 /ActualText (x)>> BDC --5 1.2.3 Td EMC');
      expect((ops[0].args[1] as PdfDict)['MCID'], 3.0);
      expect(ops[1].args, [-5.0, 1.2]);
    });

    test('kapanmayan dize hata verir', () {
      expect(() => read('(abc Tj'), throwsA(isA<ContentScanException>()));
    });
  });

  group('filtreler', () {
    test('ASCIIHex: boşluk ve tek kalan hane', () {
      expect(decodeAsciiHex(bytes('48 65\n6C6c 6F7>zz')), 'Hellop'.codeUnits);
    });

    test('ASCII85: z kısaltması ve eksik grup', () {
      expect(decodeAscii85(bytes('87cURD]i,"Ebo80~>')), 'Hello World!'.codeUnits);
      expect(decodeAscii85(bytes('<~z87cUR~>')), [0, 0, 0, 0, ...'Hell'.codeUnits]);
    });

    test('RunLength', () {
      expect(decodeRunLength(Uint8List.fromList([2, 65, 66, 67, 254, 68, 128, 9]), maxOutput: 100), 'ABCDDD'.codeUnits);
      expect(() => decodeRunLength(Uint8List.fromList([129, 0]), maxOutput: 10), throwsA(isA<PdfFormatException>()));
    });

    test('LZW: PDF belirtimindeki örnek', () {
      final data = Uint8List.fromList([0x80, 0x0B, 0x60, 0x50, 0x22, 0x0C, 0x0C, 0x85, 0x01]);
      expect(decodeLzw(data, maxOutput: 100), [45, 45, 45, 45, 45, 65, 45, 45, 45, 66]);
    });

    test('LZW: kod genişliği büyüyünce de doğru', () {
      final source = [for (var i = 0; i < 6000; i++) (i * 7 + i ~/ 13) & 0xFF];
      expect(decodeLzw(_lzw(source), maxOutput: 10000), source);
    });
  });
}

/// Sınama için basit LZW kodlayıcı (EarlyChange = 1).
Uint8List _lzw(List<int> data) {
  final out = BytesBuilder();
  var buffer = 0;
  var count = 0;
  var bits = 9;
  void put(int code) {
    buffer = buffer << bits | code;
    count += bits;
    while (count >= 8) {
      count -= 8;
      out.addByte((buffer >> count) & 0xFF);
    }
    buffer &= (1 << count) - 1;
  }

  var table = <String, int>{};
  var next = 258;
  void reset() {
    put(256);
    table = {for (var i = 0; i < 256; i++) String.fromCharCode(i): i};
    next = 258;
    bits = 9;
  }

  reset();
  var current = '';
  for (final byte in data) {
    final extended = current + String.fromCharCode(byte);
    if (table.containsKey(extended)) {
      current = extended;
      continue;
    }
    put(table[current]!);
    table[extended] = next++;
    if (next + 1 > 4095) {
      reset();
    } else if (next >= 2048) {
      bits = 12;
    } else if (next >= 1024) {
      bits = 11;
    } else if (next >= 512) {
      bits = 10;
    }
    current = String.fromCharCode(byte);
  }
  if (current.isNotEmpty) put(table[current]!);
  put(257);
  if (count > 0) out.addByte((buffer << (8 - count)) & 0xFF);
  return out.takeBytes();
}
