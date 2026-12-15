import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/export/export_plan.dart';
import 'package:pdfree/core/pdf/models/page_overlay.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/core/storage/key_value_store.dart';
import 'package:pdfree/features/document/application/document_controller.dart';
import 'package:pdfree/features/document/application/export_plan_builder.dart';
import 'package:pdfree/features/ocr/application/document_ocr.dart';

import '../../helpers/fake_pdf_engine.dart';
import '../../helpers/pdf_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('pdfree_ocr_session_'));
  tearDown(() => dir.deleteSync(recursive: true));

  const quad = [Offset(10, 10), Offset(110, 10), Offset(110, 30), Offset(10, 30)];

  test('OCR sonucu tek geri alma adımıyla eklenir, yeniden tanıma eskisinin yerini alır', () async {
    final engine = FakePdfEngine(pageCount: 2);
    final container = ProviderContainer.test(
      overrides: [
        pdfEngineProvider.overrideWithValue(engine),
        keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
      ],
    );
    final controller = container.read(documentControllerProvider.notifier);
    await controller.open(await writeTestPdf(dir), promptPassword: (_) async => null);
    final p0 = controller.session!.pages[0].id;
    final p1 = controller.session!.pages[1].id;

    controller.applyOcr({
      p0: [const OcrTextLine('Birinci', quad)],
      p1: [const OcrTextLine('İkinci', quad)],
    });
    expect(controller.session!.pages[0].overlays.whereType<OcrTextOverlay>().single.lines.single.text, 'Birinci');
    expect(
      await documentText(controller.session!, pageHeader: (n) => '# $n'),
      '# 1\nBirinci\n\n# 2\nİkinci',
    );

    controller.applyOcr({
      p0: [const OcrTextLine('Yeni', quad)],
    });
    final layers = controller.session!.pages[0].overlays.whereType<OcrTextOverlay>().toList();
    expect(layers, hasLength(1), reason: 'eski katman değişti');
    expect(layers.single.lines.single.text, 'Yeni');

    controller.undo();
    expect(controller.session!.pages[0].overlays.whereType<OcrTextOverlay>().single.lines.single.text, 'Birinci');
    controller.undo();
    expect(controller.session!.pages.expand((p) => p.overlays), isEmpty);
  });

  test('plan: OCR katmanı görünmez metin işlemine dönüşür (taban çizgisi kutunun %20 yukarısı)', () {
    final line = ExportPlanBuilder.invisibleTextOp([const OcrTextLine('Satır', quad)]).lines.single;
    expect(line.width, closeTo(100, 1e-9));
    expect(line.height, closeTo(20, 1e-9));
    expect(line.origin.dx, closeTo(10, 1e-9));
    expect(line.origin.dy, closeTo(26, 1e-9));
    expect(line.xAxis - line.origin, const Offset(1, 0));
    expect(line.yAxis - line.origin, const Offset(0, -1));
    expect(ExportPlanBuilder.invisibleTextOp([const OcrTextLine('  ', quad)]).lines, isEmpty);
  });

  test('BGRA → RGBA', () {
    expect(bgraToRgba(Uint8List.fromList([1, 2, 3, 4])), [3, 2, 1, 4]);
  });

  test('InvisibleTextOp dışa aktarma planının bir içeriğidir', () {
    const op = InvisibleTextOp(lines: []);
    expect(op, isA<ExportOp>());
  });
}
