import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/app/licenses.dart';

/// Uygulamayla dağıtılan yerel kitaplıkların bildirimleri "Lisanslar" sayfasında bulunmalı.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PDFium ve içindeki kitaplıkların bildirimleri eksiksiz', () async {
    registerBundledLicenses();
    final texts = <String, String>{};
    await for (final entry in LicenseRegistry.licenses) {
      for (final package in entry.packages) {
        texts[package] = '${texts[package] ?? ''}\n${entry.paragraphs.map((p) => p.text).join('\n')}';
      }
    }
    for (final name in ['OpenJPEG', 'Marti Maria', 'FreeType', 'Anti-Grain Geometry', 'libjpeg-turbo', 'zlib']) {
      expect(texts['PDFium'], contains(name));
    }
    expect(texts.keys, containsAll(['Noto Sans', 'ONNX Runtime', 'PaddleOCR']));
  });
}
