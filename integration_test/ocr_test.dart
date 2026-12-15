import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfree/core/ocr/paddle_ocr_engine.dart';

/// Gerçek PaddleOCR modelleri + ONNX Runtime ile uçtan uca OCR (Türkçe metin).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// Beyaz zemine siyah satırlar çizilmiş RGBA resim.
  Future<(ui.Image, int, int)> render(List<String> lines, {double fontSize = 40, double angle = 0}) async {
    const width = 1400;
    final height = (lines.length * fontSize * 2 + 80).round();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(const Color(0xFFFFFFFF), BlendMode.src);
    canvas
      ..translate(width / 2, height / 2)
      ..rotate(angle)
      ..translate(-width / 2, -height / 2);
    for (var i = 0; i < lines.length; i++) {
      final painter = TextPainter(
        text: TextSpan(
          text: lines[i],
          style: TextStyle(fontFamily: 'NotoSans', fontSize: fontSize, color: const Color(0xFF000000)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, Offset(60, 40 + i * fontSize * 2));
    }
    final image = await recorder.endRecording().toImage(width, height);
    return (image, width, height);
  }

  testWidgets('Türkçe satırlar doğru okunur, okuma sırası korunur', (tester) async {
    await tester.pumpWidget(const SizedBox());
    final engine = PaddleOcrEngine();
    addTearDown(engine.dispose);
    final lines = [
      'Merhaba Dünya',
      'Kırmızı ışıkta durun.',
      'Şirketimizin çalışanları ödül aldı.',
      'Türkiye Cumhuriyeti Kimlik Kartı',
      'ÇIKIŞ KAPISI GİRİŞ YAPILMAZ',
      'Öğrenci belgesi 2026',
    ];
    final (image, w, h) = await tester.runAsync(() => render(lines)) as (ui.Image, int, int);
    final bytes = (await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
    final watch = Stopwatch()..start();
    final result = (await tester.runAsync(() => engine.recognize(bytes.buffer.asUint8List(), w, h)))!;
    // ignore: avoid_print
    print('OCR (${watch.elapsedMilliseconds} ms): ${result.map((l) => '${l.text} [${l.confidence.toStringAsFixed(2)}]').join(' | ')}');
    final got = result.map((l) => l.text).toList();
    expect(got, hasLength(lines.length));
    var exact = 0;
    for (var i = 0; i < lines.length; i++) {
      if (got[i] == lines[i]) exact++;
    }
    expect(exact, greaterThanOrEqualTo(lines.length - 1), reason: 'en fazla bir satırda küçük hata');
    for (final line in result) {
      expect(line.confidence, greaterThan(0.8));
      expect(line.box, hasLength(4));
    }
  });

  testWidgets('hafif eğik (3°) satırlar da okunur', (tester) async {
    await tester.pumpWidget(const SizedBox());
    final engine = PaddleOcrEngine();
    addTearDown(engine.dispose);
    final (image, w, h) = await tester.runAsync(() => render(['Eğik satır testi', 'İkinci satır'], angle: 0.05)) as (ui.Image, int, int);
    final bytes = (await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
    final result = (await tester.runAsync(() => engine.recognize(bytes.buffer.asUint8List(), w, h)))!;
    // ignore: avoid_print
    print('Eğik OCR: ${result.map((l) => l.text).join(' | ')}');
    expect(result.map((l) => l.text).join(' '), allOf(contains('Eğik'), contains('kinci')));
  });
}
