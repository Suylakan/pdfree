import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/models/page_overlay.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/core/pdf/text_lines.dart';
import 'package:pdfree/core/storage/key_value_store.dart';
import 'package:pdfree/features/annotate/application/editor_tools.dart';
import 'package:pdfree/features/document/application/document_controller.dart';
import 'package:pdfree/features/edit_text/application/text_line_edit.dart';

import '../../helpers/fake_pdf_engine.dart';
import '../../helpers/pdf_fixtures.dart';

/// Yazılan metin anında oturumdadır: düzenleyici nasıl kapanırsa kapansın kaybolmaz.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late ProviderContainer container;
  late DocumentController document;
  late TextLineEditController edits;
  late String page;

  final line = buildTextLine([
    const PdfTextObject(
      index: 0,
      text: 'Tutar 1500',
      bounds: Rect.fromLTWH(10, 10, 100, 12),
      origin: Offset(10, 20),
      direction: Offset(1, 0),
      fontSize: 12,
      fontKey: 1,
      fontName: 'Helvetica',
      color: 0xFF000000,
      renderMode: 0,
    ),
  ]);

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('pdfree_line_edit_');
    container = ProviderContainer.test(
      overrides: [
        pdfEngineProvider.overrideWithValue(FakePdfEngine(pageCount: 2)),
        keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
      ],
    );
    document = container.read(documentControllerProvider.notifier);
    await document.open(await writeTestPdf(dir), promptPassword: (_) async => null);
    page = document.session!.pages.first.id;
    container.read(editorToolProvider.notifier).select(EditorTool.editText);
    container.listen(textLineEditProvider, (_, _) {});
    edits = container.read(textLineEditProvider.notifier);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  TextEditOverlay? overlay() => document.session!.pages.first.overlays.whereType<TextEditOverlay>().firstOrNull;
  DocumentState state() => container.read(documentControllerProvider);

  test('her harf oturuma işlenir; kapanınca tek geri alma adımı', () {
    edits.open(page, line);
    expect(state().isDirty, isFalse);
    edits.change('Tutar 150');
    edits.change('Tutar 2750');
    expect(overlay()!.text, 'Tutar 2750');
    expect(state().isDirty, isTrue, reason: 'düzenleyici açıkken de kaydedilmemiş değişiklik var');
    edits.finish();
    expect(container.read(textLineEditProvider), isNull);
    document.undo();
    expect(overlay(), isNull);
    expect(state().isDirty, isFalse);
    document.redo();
    expect(overlay()!.text, 'Tutar 2750');
  });

  test('Esc ve başlangıç metnine dönmek geçmişte iz bırakmaz', () {
    edits.open(page, line);
    edits.change('X');
    edits.cancel();
    expect(overlay(), isNull);
    expect(state().canUndo, isFalse);
    expect(state().isDirty, isFalse);

    edits.open(page, line);
    edits.change('X');
    edits.change('Tutar 1500');
    edits.finish();
    expect(state().canUndo, isFalse);
  });

  test('var olan düzenlemede Esc önceki düzenlemeye, özgün metin düzenlemenin kalkmasına döner', () {
    edits.apply(page, line, 'Tutar 2750');
    final existing = overlay()!;
    edits.open(page, line, existing: existing);
    edits.change('Tutar 9');
    edits.cancel();
    expect(overlay()!.text, 'Tutar 2750');

    edits.open(page, line, existing: existing);
    edits.change('Tutar 1500');
    edits.finish();
    expect(overlay(), isNull);
    document.undo();
    expect(overlay()!.text, 'Tutar 2750');
  });

  test('araç değişince ve geri al\'da açık düzenleyici kapanır, metin kalır', () {
    edits.open(page, line);
    edits.change('Tutar 7');
    container.read(editorToolProvider.notifier).select(EditorTool.select);
    expect(container.read(textLineEditProvider), isNull);
    expect(overlay()!.text, 'Tutar 7');
  });

  test('örtü rengi sonradan gelir: düzenleyici kapanmış olsa da işlenir, geri alma adımı eklemez', () async {
    final color = Completer<int>();
    edits.open(page, line, sampleCover: () => color.future);
    edits.change('Tutar 2750');
    edits.finish();
    expect(overlay()!.coverColor, 0xFFFFFFFF);
    color.complete(0xFFFFEECC);
    await pumpEventQueue();
    expect(overlay()!.coverColor, 0xFFFFEECC);
    expect(overlay()!.text, 'Tutar 2750');
    document.undo();
    expect(overlay(), isNull);
    document.redo();
    expect(overlay()!.coverColor, 0xFFFFEECC);
  });

  test('kaydetme sırasında yazılan metin zaten kaydedilen sürümdedir', () async {
    edits.open(page, line);
    edits.change('Tutar 2750');
    final saved = await document.runExclusiveSave(() async => document.session);
    expect(saved!.pages.first.overlays.whereType<TextEditOverlay>().single.text, 'Tutar 2750');
  });
}
