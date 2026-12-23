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
import 'package:pdfree/features/edit_text/application/text_line_edit.dart';
import 'package:pdfree/features/edit_text/presentation/text_edit_layer.dart';
import 'package:pdfree/features/home/presentation/home_screen.dart';
import 'package:pdfrx/pdfrx.dart';

import '../test/helpers/window_focus.dart';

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
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  testWidgets('metni düzenle: satıra dokun → yaz → kaydet', (tester) async {
    ignoreWindowFocusChanges(tester);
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
    await tester.ensureVisible(find.byTooltip('Metni düzenle').first); // dar pencerede kaydırılır
    await tester.pump();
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

  testWidgets('Enter\'a basmadan kaydetmek, kaydırmak, geri almak yazılanı kaybettirmez', (tester) async {
    ignoreWindowFocusChanges(tester);
    await pdfrxFlutterInitialize();
    final dir = Directory.systemTemp.createTempSync('pdfree_it_edit2_');
    final path = '${dir.path}/fatura.pdf';
    final doc = pw.Document()
      ..addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              for (final text in ['Invoice 2025', 'Total 1500'])
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 30),
                  child: pw.Text(text, style: pw.TextStyle(font: pw.Font.helvetica(), fontSize: 18)),
                ),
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
    TextEditOverlay? edit() => state().session!.pages.first.overlays.whereType<TextEditOverlay>().firstOrNull;

    await tester.ensureVisible(find.byTooltip('Metni düzenle').first); // dar pencerede kaydırılır
    await tester.pump();
    await tester.tap(find.byTooltip('Metni düzenle').first);
    await settle(tester, 20);
    final layer = find.byType(TextEditLayer).first;
    final page = container.read(pdfrxEngineProvider).viewDocument(state().session!.viewId)!.pages.first;
    Offset onScreen(Offset p) {
      final rect = tester.getRect(layer);
      return rect.topLeft + p * (rect.width / page.width);
    }

    final session = state().session!;
    final key = (sourceId: session.pages.first.sourceId, sourceIndex: session.pages.first.sourceIndex);
    List<PdfTextLine>? lines;
    for (var i = 0; i < 100 && lines == null; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      lines = container.read(textLinesProvider(key)).value;
    }
    final [invoice, total] = lines!;
    final field = find.descendant(of: layer, matching: find.byType(TextField));

    // Sayfayı sürüklemek düzenleyiciyi kapatmaz.
    await tester.tapAt(onScreen(invoice.bounds.center));
    await settle(tester, 10);
    await tester.enterText(field, 'Invoice 2026');
    final empty = Offset(page.width / 2, page.height * 0.3); // boş ama ekranda görünen yer
    final top = tester.getRect(layer).top;
    // Adım adım: görüntüleyici, eşiği aşan ilk hareketi kaydırmaya saymaz.
    await tester.timedDragFrom(onScreen(empty), const Offset(0, -120), const Duration(milliseconds: 300));
    await settle(tester, 10);
    expect(tester.getRect(layer).top, lessThan(top - 10), reason: 'düzenleyici açıkken sayfa kaydırılabilir');
    expect(field, findsOneWidget);
    expect(state().isDirty, isTrue, reason: 'yazılan metin hemen oturumda');

    // Boş yere dokunmak uygular; "satır yok" iletisi çıkmaz.
    await tester.tapAt(onScreen(empty));
    await settle(tester, 10);
    expect(field, findsNothing);
    expect(find.text('Burada düzenlenebilir bir satır yok'), findsNothing);
    expect(edit()?.text, 'Invoice 2026');

    // Tab da bitirir.
    await tester.tapAt(onScreen(total.bounds.center));
    await settle(tester, 10);
    await tester.enterText(field, 'Total 1');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await settle(tester, 5);
    expect(field, findsNothing);
    await ctrl(tester, LogicalKeyboardKey.keyZ);
    await settle(tester, 5);
    expect(state().session!.pages.first.overlays, hasLength(1), reason: 'yalnızca son düzenleme geri alındı');

    // Desteklenmeyen karakter alınmaz, kullanıcıya söylenir.
    await tester.tapAt(onScreen(total.bounds.center));
    await settle(tester, 10);
    await tester.enterText(field, 'Total 99 日');
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, 'Total 99 ');
    expect(find.textContaining('日'), findsOneWidget);

    // Enter'a basmadan Ctrl+S.
    await tester.enterText(field, 'Total 9900');
    await ctrl(tester, LogicalKeyboardKey.keyS);
    await settle(tester, 10);
    expect(field, findsNothing);
    await tester.tap(find.text('Üzerine yaz'));
    for (var i = 0; i < 150 && (state().busy != null || state().isDirty); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settle(tester, 20);
    final saved = await PdfDocument.openFile(path);
    final text = (await saved.pages.first.loadStructuredText(ensureLoaded: true)).fullText;
    await saved.dispose();
    expect(text, contains('Invoice 2026'));
    expect(text, contains('Total 9900'));
    expect(text, isNot(contains('1500')));
    expect(tester.takeException(), isNull);
  });
}
