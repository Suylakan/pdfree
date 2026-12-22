import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfree/core/files/safe_file_writer.dart';
import 'package:pdfree/core/pdf/export/export_plan.dart';
import 'package:pdfree/core/pdf/pdfrx/page_text_rects.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/features/annotate/application/text_snapping.dart';
import 'package:pdfrx/pdfrx.dart';

/// Altı / üstü çizgileri kaydedilen dosyada METNİN yönünü izler (gerçek PDFium çizimiyle).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('pdfree_markup_');
    Pdfrx.cacheDirectoryPath = dir.path;
    await pdfrxFlutterInitialize();
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  /// Kaydedilen sayfada belirgin mavi piksellerin kapladığı alan (punto).
  Future<Rect> blueArea(PdfPage page) async {
    const k = 4.0;
    final w = page.width * k, h = page.height * k;
    final image = (await page.render(fullWidth: w, fullHeight: h, backgroundColor: 0xFFFFFFFF))!;
    final px = image.pixels; // BGRA
    var l = double.infinity, t = double.infinity, r = -1.0, b = -1.0;
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final i = (y * image.width + x) * 4;
        if (px[i] > 200 && px[i + 1] < 120 && px[i + 2] < 120) {
          l = math.min(l, x.toDouble());
          t = math.min(t, y.toDouble());
          r = math.max(r, x + 1);
          b = math.max(b, y + 1);
        }
      }
    }
    image.dispose();
    return Rect.fromLTRB(l / k, t / k, r / k, b / k);
  }

  Future<Rect> exported(MarkupKind kind, MarkupLine line) async {
    final engine = PdfrxPdfEngine();
    addTearDown(engine.closeAll);
    final plan = ExportPlan(
      pages: [
        ExportPage.blank(const Size(300, 300), ops: [MarkupOp(kind: kind, lines: [line], color: 0xFF0000FF)]),
      ],
    );
    final out = '${dir.path}/${kind.name}_${line.quarterTurns}.pdf';
    await SafeFileWriter.commit(await engine.exportToTemp(plan, nearPath: out), out);
    final doc = await PdfDocument.openFile(out);
    addTearDown(doc.dispose);
    return blueArea(doc.pages.single);
  }

  const vertical = Rect.fromLTWH(100, 50, 20, 200);
  const flat = Rect.fromLTWH(50, 100, 200, 20);
  final thickness = const MarkupLine(flat).strokeWidth;

  for (final (turns, rect, line) in [
    (0, flat, Rect.fromLTRB(50, 120 - thickness, 250, 120)),
    (1, vertical, Rect.fromLTRB(100, 50, 100 + thickness, 250)),
    (2, flat, Rect.fromLTRB(50, 100, 250, 100 + thickness)),
    (3, vertical, Rect.fromLTRB(120 - thickness, 50, 120, 250)),
  ]) {
    test('altı çizgi, $turns çeyrek dönük metnin altında', () async {
      final area = await exported(MarkupKind.underline, MarkupLine(rect, quarterTurns: turns));
      for (final (got, want) in [
        (area.left, line.left),
        (area.top, line.top),
        (area.right, line.right),
        (area.bottom, line.bottom),
      ]) {
        expect(got, closeTo(want, 0.6), reason: '$area / $line');
      }
    });
  }

  test('üstü çizgi dikey metnin ortasından geçer', () async {
    final area = await exported(MarkupKind.strikeout, const MarkupLine(vertical, quarterTurns: 3));
    expect(area.center.dx, closeTo(110, 0.5));
    expect(area.width, lessThan(3));
    expect(area.height, closeTo(200, 1));
  });

  test('gerçek dikey metin: yön PDFium\'un karakter kutularından bulunur', () async {
    for (final (angle, turns) in [(math.pi / 2, 3), (-math.pi / 2, 1), (0.0, 0)]) {
      final doc = pw.Document()
        ..addPage(
          pw.Page(
            pageFormat: const pdf.PdfPageFormat(300, 300),
            build: (_) => pw.Center(
              child: pw.Transform.rotateBox(
                angle: angle,
                child: pw.Text('Sutun basligi 2026', style: pw.TextStyle(font: pw.Font.helvetica(), fontSize: 16)),
              ),
            ),
          ),
        );
      final opened = await PdfDocument.openData(await doc.save());
      final page = opened.pages.single;
      final chars = charRectsInPageSpace(await page.loadStructuredText(ensureLoaded: true), page);
      final all = chars.where((r) => r.width > 0.01).reduce((a, b) => a.expandToInclude(b));
      final lines = markupLinesForDrag(chars, all.topLeft, all.bottomRight);
      expect(lines, hasLength(1), reason: '$angle: $lines');
      expect(lines.single.quarterTurns, turns, reason: '$angle');
      await opened.dispose();
    }
  });
}
