import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfree/app/app.dart';
import 'package:pdfree/app/router.dart';
import 'package:pdfree/core/pdf/models/page_overlay.dart';
import 'package:pdfree/core/pdf/text_lines.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/features/document/application/document_controller.dart';
import 'package:pdfree/features/edit_text/presentation/text_edit_layer.dart';
import 'package:pdfree/features/home/presentation/home_screen.dart';
import 'package:pdfrx/pdfrx.dart';

/// Uçtan uca: Metni düzenle aracı → satıra dokun → yaz → Enter → geri al / yinele →
/// kaydet (üzerine yaz) → dosyada yeni metin, eski metin yok.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle(WidgetTester tester, [int frames = 30]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  testWidgets('metni düzenle: satıra dokun → yaz → kaydet', (tester) async {
    await pdfrxFlutterInitialize();
    final dir = Directory.systemTemp.createTempSync('pdfree_it_edit_');
    final path = '${dir.path}/sozlesme.pdf';
    final doc = pw.Document()
      ..addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('Contract amount: 1500 EUR', style: pw.TextStyle(font: pw.Font.helvetica(), fontSize: 18)),
              pw.SizedBox(height: 20),
              pw.Text('Signed in Berlin', style: pw.TextStyle(font: pw.Font.helvetica(), fontSize: 12)),
            ],
          ),
        ),
      );
    await File(path).writeAsBytes(await doc.save());

    await tester.pumpWidget(const ProviderScope(child: PdfreeApp()));
    await settle(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(HomeScreen)));
    expect(await container.read(documentControllerProvider.notifier).open(path, promptPassword: (_) async => null), isNull);
    container.read(routerProvider).push(AppRoutes.editor);
    await settle(tester, 60);
    DocumentState state() => container.read(documentControllerProvider);

    // Araç: Metni düzenle (araç çubuğu düğmesi)
    await tester.tap(find.byTooltip('Metni düzenle').first);
    await settle(tester, 20);
    final layer = find.byType(TextEditLayer).first;
    expect(layer, findsOneWidget);
    // Satırlar okunana kadar bekle
    final session = state().session!;
    final key = (sourceId: session.pages.first.sourceId, sourceIndex: session.pages.first.sourceIndex);
    List<PdfTextLine>? lines;
    for (var i = 0; i < 100 && lines == null; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      lines = container.read(textLinesProvider(key)).value;
    }
    expect(lines!.map((l) => l.text), ['Contract amount: 1500 EUR', 'Signed in Berlin']);

    // Satıra dokun: sayfa katmanının ekrandaki kutusuna göre konum
    final pageRect = tester.getRect(layer);
    final page = container.read(pdfrxEngineProvider).viewDocument(session.viewId)!.pages.first;
    final scale = pageRect.width / page.width;
    Offset onScreen(Offset p) => pageRect.topLeft + p * scale;
    final target = lines.first;
    // "1500" sözcüğünün üstüne dokun
    await tester.tapAt(onScreen(Offset(target.bounds.left + target.bounds.width * 0.7, target.bounds.center.dy)));
    await settle(tester, 10);
    final field = find.descendant(of: layer, matching: find.byType(TextField));
    expect(field, findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, 'Contract amount: 1500 EUR');

    await tester.enterText(field, 'Contract amount: 2750 EUR');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester, 10);
    expect(field, findsNothing, reason: 'Enter düzenleyiciyi kapatır');
    TextEditOverlay? edit() => state().session!.pages.first.overlays.whereType<TextEditOverlay>().firstOrNull;
    expect(edit()?.text, 'Contract amount: 2750 EUR');
    expect(state().isDirty, isTrue);

    // Geri al / yinele
    await ctrl(tester, LogicalKeyboardKey.keyZ);

    await settle(tester, 5);
    expect(edit(), isNull);
    await ctrl(tester, LogicalKeyboardKey.keyY);
    await settle(tester, 5);
    expect(edit()?.text, 'Contract amount: 2750 EUR');

    // Aynı satırı yeniden düzenle → Esc vazgeçer
    await tester.tapAt(onScreen(target.bounds.center));
    await settle(tester, 10);
    expect(tester.widget<TextField>(field).controller!.text, 'Contract amount: 2750 EUR');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester, 5);
    expect(field, findsNothing);
    expect(edit()?.text, 'Contract amount: 2750 EUR');

    // Kaydet → Üzerine yaz
    await tester.tap(find.text('Kaydet').first);
    await settle(tester, 10);
    await tester.tap(find.text('Üzerine yaz'));
    for (var i = 0; i < 150 && (state().busy != null || state().isDirty); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settle(tester, 20);
    expect(state().isDirty, isFalse);

    final saved = await PdfDocument.openFile(path);
    final text = (await saved.pages.first.loadStructuredText(ensureLoaded: true)).fullText;
    await saved.dispose();
    expect(text, contains('Contract amount: 2750 EUR'));
    expect(text, isNot(contains('1500')));
    expect(text, contains('Signed in Berlin'));
    expect(tester.takeException(), isNull);
  });
}
