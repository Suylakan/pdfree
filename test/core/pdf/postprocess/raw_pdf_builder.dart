import 'dart:io';
import 'dart:typed_data';

import 'package:pdfree/core/pdf/postprocess/pdf_document.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_objects.dart';

/// Testler için elle PDF kurar: nesne gövdeleri (latin1 metin) → doğru xref'li dosya.
///
/// Gövde, `N 0 obj` ile `endobj` arasındaki metindir (akışlar dahil).
Uint8List buildRawPdf(
  Map<int, String> objects, {
  String trailer = '/Root 1 0 R',
  String version = '1.4',
  bool corruptOffsets = false,
  bool omitXref = false,
}) {
  final out = BytesBuilder();
  void add(String s) => out.add(s.codeUnits.map((c) => c & 0xFF).toList());
  add('%PDF-$version\n%âãÏÓ\n');
  final offsets = <int, int>{};
  final nums = objects.keys.toList()..sort();
  for (final n in nums) {
    offsets[n] = out.length;
    add('$n 0 obj\n${objects[n]}\nendobj\n');
  }
  final size = (nums.isEmpty ? 0 : nums.last) + 1;
  final xrefAt = out.length;
  if (!omitXref) {
    add('xref\n0 $size\n');
    for (var n = 0; n < size; n++) {
      final off = offsets[n];
      if (off == null) {
        add('0000000000 ${n == 0 ? 65535 : 0} f\r\n');
      } else {
        // Bozuk ofset: her nesne 7 bayt kaydırılır.
        final shown = corruptOffsets ? off + 7 : off;
        add('${shown.toString().padLeft(10, '0')} 00000 n\r\n');
      }
    }
    add('trailer\n<< /Size $size $trailer >>\n');
  }
  add('startxref\n$xrefAt\n%%EOF\n');
  return out.takeBytes();
}

/// Basit tek sayfalık belge gövdeleri (1 = katalog, 2 = sayfalar, 3 = sayfa, 4 = içerik).
Map<int, String> simpleDocument({String content = 'BT /F1 12 Tf 72 712 Td (Hello) Tj ET'}) => {
      1: '<< /Type /Catalog /Pages 2 0 R >>',
      2: '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      3: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R '
          '/Resources << /Font << /F1 5 0 R >> >> >>',
      4: '<< /Length ${content.length} >>\nstream\n$content\nendstream',
      5: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    };

/// Bir PDF dosyasındaki tüm kullanımdaki nesneleri okur (doğrulama için).
class ParsedPdf {
  ParsedPdf(this.doc);

  factory ParsedPdf.file(String path) => ParsedPdf(PdfInputDocument.open(path));

  final PdfInputDocument doc;

  Iterable<int> get numbers => doc.entries.entries.where((e) => e.value.inUse).map((e) => e.key);

  Object? operator [](int n) => doc.getObject(n);

  /// Akışın çözülmüş verisi (yalnızca Flate ya da filtresiz; diğerleri ham).
  Uint8List streamData(PdfStream s) {
    final filters = filterNames(doc.resolve(s.dict['Filter']));
    if (filters.length == 1 && filters.first == 'FlateDecode') return doc.decodeStream(s);
    return doc.readRaw(s);
  }

  /// Tüm akışların (çözülmüş) içeriğini ve tüm dizeleri tek metinde birleştirir.
  String allText() {
    final buf = StringBuffer();
    void scan(Object? v) {
      if (v is PdfString) buf.write('${v.latin1}\n');
      if (v is List) v.forEach(scan);
      if (v is PdfDict) v.entries.values.forEach(scan);
    }

    for (final n in numbers) {
      final o = doc.getObject(n);
      if (o is PdfStream) {
        scan(o.dict);
        buf.write(String.fromCharCodes(streamData(o)));
        buf.write('\n');
      } else {
        scan(o);
      }
    }
    return buf.toString();
  }

  void close() => doc.close();
}

/// Geçici dosyaya yazar.
String writeTemp(Directory dir, String name, List<int> bytes) {
  final f = File('${dir.path}${Platform.pathSeparator}$name')..writeAsBytesSync(bytes);
  return f.path;
}
