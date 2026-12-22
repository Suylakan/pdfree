import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/files/safe_file_writer.dart';
import 'package:pdfree/core/pdf/export/export_plan.dart';
import 'package:pdfree/core/pdf/models/page_overlay.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/features/document/application/export_plan_builder.dart';
import 'package:pdfrx/pdfrx.dart';

/// OCR katmanı: görünmez metin PDF'e yazılır; metin çıkarılabilir ama sayfada görünmez.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('pdfree_invisible_');
    Pdfrx.cacheDirectoryPath = dir.path;
    await pdfrxFlutterInitialize();
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  test('görünmez Türkçe metin aranabilir; sayfa beyaz kalır; satır genişliğine oturur', () async {
    final font = (await rootBundle.load(kTextBoxFontAsset)).buffer.asUint8List();
    final engine = PdfrxPdfEngine();
    addTearDown(engine.closeAll);
    const line = OcrTextLine('Şirketimizin çalışanları İstanbul', [
      Offset(100, 200),
      Offset(400, 200),
      Offset(400, 230),
      Offset(100, 230),
    ]);
    final plan = ExportPlan(
      fontBytes: font,
      pages: [
        ExportPage.blank(const Size(500, 400), ops: [ExportPlanBuilder.invisibleTextOp([line])]),
      ],
    );
    final out = '${dir.path}/ocr.pdf';
    await SafeFileWriter.commit(await engine.exportToTemp(plan, nearPath: out), out);

    final doc = await PdfDocument.openFile(out);
    addTearDown(doc.dispose);
    final page = doc.pages.single;
    final text = await page.loadStructuredText(ensureLoaded: true);
    expect(text.fullText.replaceAll(RegExp(r'\s+'), ' ').trim(), 'Şirketimizin çalışanları İstanbul');
    // Karakterlerin kapladığı alan OCR kutusunun genişliğine yakın (seçim / arama vurgusu doğru yerde).
    final rects = text.charRects.where((r) => r.width > 0).toList();
    final left = rects.map((r) => r.left).reduce((a, b) => a < b ? a : b);
    final right = rects.map((r) => r.right).reduce((a, b) => a > b ? a : b);
    expect(left, closeTo(100, 8));
    expect(right, closeTo(400, 12));

    // Görünmez: sayfa tamamen beyaz çizilir.
    final image = await page.render(width: 100, height: 80, fullWidth: 100, fullHeight: 80, backgroundColor: 0xFFFFFFFF);
    final px = image!.pixels;
    for (var i = 0; i < px.length; i += 4) {
      expect(px[i], 255, reason: 'görünmez metin piksel boyamamalı');
    }
    image.dispose();
  });

  test('gömülü fontta olmayan simgeler metinde kaybolmaz (/ActualText)', () async {
    final font = (await rootBundle.load(kTextBoxFontAsset)).buffer.asUint8List();
    final engine = PdfrxPdfEngine();
    addTearDown(engine.closeAll);
    List<Offset> quad(double y) => [Offset(50, y), Offset(400, y), Offset(400, y + 20), Offset(50, y + 20)];
    final plan = ExportPlan(
      fontBytes: font,
      pages: [
        ExportPage.blank(
          const Size(500, 400),
          ops: [
            ExportPlanBuilder.invisibleTextOp([
              OcrTextLine('Sıcaklık ≥ 40 → uyarı ✓', quad(100)),
              OcrTextLine('Sonraki satır', quad(200)),
            ]),
          ],
        ),
      ],
    );
    final out = '${dir.path}/symbols.pdf';
    await SafeFileWriter.commit(await engine.exportToTemp(plan, nearPath: out), out);
    final doc = await PdfDocument.openFile(out);
    addTearDown(doc.dispose);
    final text = (await doc.pages.single.loadStructuredText(ensureLoaded: true)).fullText;
    expect(text, contains('Sıcaklık ≥ 40 → uyarı ✓'));
    expect(text, contains('Sonraki satır'));
  });
}
