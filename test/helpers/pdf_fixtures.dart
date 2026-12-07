import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

/// Testler için gerçek, geçerli bir PDF üretir (her sayfada "Sayfa N" yazar).
Future<Uint8List> buildTestPdf({int pageCount = 3}) {
  final doc = pw.Document();
  for (var i = 1; i <= pageCount; i++) {
    doc.addPage(pw.Page(build: (context) => pw.Center(child: pw.Text('Page $i'))));
  }
  return doc.save();
}

/// Geçici klasöre PDF yazar ve yolunu döndürür.
Future<String> writeTestPdf(Directory dir, {String name = 'ornek.pdf', int pageCount = 3}) async {
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  await file.writeAsBytes(await buildTestPdf(pageCount: pageCount));
  return file.path;
}
