import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/font_coverage.dart';
import 'package:pdfree/features/document/application/export_plan_builder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Noto Sans: Türkçe ve para simgeleri var; emoji, Çince ve oklar yok', () async {
    final coverage = FontCoverage.parse((await rootBundle.load(kTextBoxFontAsset)).buffer.asUint8List());
    expect(coverage.missingIn('Şğüöçıİ ĞÜŞÖÇ ₺ € £ “ ” – — … ° ² ½ АБВ αβγ'), isEmpty);
    expect(coverage.missingIn('Tamam 👍 日本 → →'), '👍日本→');
    expect(coverage.has(0x0A), isFalse);
  });

  test('okunamayan font: denetim yapılmaz', () {
    expect(FontCoverage.parse(Uint8List(3)).has(0x4E00), isTrue);
    expect(FontCoverage.parse(Uint8List(64)).has(0x41), isTrue);
  });
}
