import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfree/app/app.dart';
import 'package:pdfree/app/router.dart';
import 'package:pdfree/core/pdf/models/form_field.dart';
import 'package:pdfree/core/pdf/models/page_overlay.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/features/convert/application/convert_controller.dart';
import 'package:pdfree/features/convert/presentation/images_to_pdf_screen.dart';
import 'package:pdfree/features/document/application/document_controller.dart';
import 'package:pdfree/features/home/presentation/home_screen.dart';
import 'package:pdfree/features/pages/presentation/page_organizer.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

import '../test/helpers/pdf_fixtures.dart';
import '../test/helpers/window_focus.dart';

/// Gerçek uygulamayı gerçek pencerede ve gerçek PDFium ile süren uçtan uca senaryo.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle(WidgetTester tester, [int frames = 30]) async {
    // PdfViewer sürekli küçük animasyonlar yapabildiği için pumpAndSettle yerine sabit kare.
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Ctrl+[key].
  Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  testWidgets('aç → çiz → geri al → sayfa döndür → metin ekle → üzerine kaydet', (tester) async {
    ignoreWindowFocusChanges(tester);
    await pdfrxFlutterInitialize();
    final dir = Directory.systemTemp.createTempSync('pdfree_it_');
    final path = await writeTestPdf(dir, name: 'senaryo.pdf', pageCount: 3);

    await tester.pumpWidget(const ProviderScope(child: PdfreeApp()));
    await settle(tester);
    expect(find.text('PDF Aç'), findsWidgets);

    // Belgeyi aç ve düzenleyiciye geç (dosya seçici penceresi yerine doğrudan).
    final container = ProviderScope.containerOf(tester.element(find.byType(HomeScreen)));
    expect(await container.read(documentControllerProvider.notifier).open(path, promptPassword: (_) async => null), isNull);
    container.read(routerProvider).push(AppRoutes.editor);
    await settle(tester, 60);
    expect(find.byType(PdfViewer), findsOneWidget);
    DocumentState state() => container.read(documentControllerProvider);
    int overlayCount() => state().session!.pages.fold(0, (n, p) => n + p.overlays.length);

    // Kalem: sayfanın üzerine çiz
    await tester.ensureVisible(find.byTooltip('Kalem').first); // dar pencerede kaydırılır
    await tester.pump();
    await tester.tap(find.byTooltip('Kalem'));
    await settle(tester, 5);
    final viewer = tester.getRect(find.byType(PdfViewer));
    await tester.dragFrom(viewer.center - const Offset(80, 120), const Offset(160, 60));
    await settle(tester, 5);
    expect(overlayCount(), 1, reason: 'çizim eklenmeli');
    expect(state().isDirty, isTrue);

    // Ctrl+Z ile geri al
    await ctrl(tester, LogicalKeyboardKey.keyZ);
    await settle(tester, 5);
    expect(overlayCount(), 0, reason: 'Ctrl+Z çizimi geri almalı');

    // Sayfa düzenleyici: ilk sayfayı seç ve sağa döndür
    await tester.tap(find.byTooltip('Sayfaları düzenle'));
    await settle(tester, 20);
    expect(find.byType(PageOrganizer), findsOneWidget);
    await tester.tap(find.text('1').last);
    await settle(tester, 5);
    await tester.tap(find.byTooltip('Sağa döndür'));
    await settle(tester, 10);
    expect(state().session!.pages.first.quarterTurns, 1);
    await tester.tap(find.text('Bitti'));
    await settle(tester, 20);

    // Metin aracı: sayfaya dokun, yaz, onayla
    await tester.ensureVisible(find.byTooltip('Metin').first); // dar pencerede kaydırılır
    await tester.pump();
    await tester.tap(find.byTooltip('Metin'));
    await settle(tester, 5);
    await tester.tapAt(viewer.center);
    await settle(tester, 10);
    await tester.enterText(find.byType(TextField).last, 'Merhaba Dünya ğşı');
    await tester.tap(find.text('Bitti').last);
    await settle(tester, 10);
    final texts = state().session!.pages.expand((p) => p.overlays).whereType<TextBoxOverlay>();
    expect(texts.single.text, 'Merhaba Dünya ğşı');

    // Kaydet → "Üzerine yaz"
    await tester.tap(find.text('Kaydet').first);
    await settle(tester, 10);
    expect(find.text('Orijinal dosyanın üzerine yazılsın mı?'), findsOneWidget);
    await tester.tap(find.text('Üzerine yaz'));
    for (var i = 0; i < 100 && (state().busy != null || state().isDirty); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settle(tester, 20);
    expect(state().isDirty, isFalse);
    expect(state().session, isNotNull, reason: 'kaydedilen dosya yeniden açılmalı');
    expect(find.byType(PdfViewer), findsOneWidget);

    // Kaydedilen dosya: ilk sayfa döndürülmüş, metin gömülmüş
    final check = await PdfDocument.openFile(path);
    await check.loadPagesProgressively();
    expect(check.pages.first.rotation, PdfPageRotation.clockwise90);
    final allText = StringBuffer();
    for (final page in check.pages) {
      allText.write((await page.loadStructuredText(ensureLoaded: true)).fullText);
    }
    expect(allText.toString().replaceAll(RegExp(r'\s+'), ' '), contains('Merhaba Dünya ğşı'));
    await check.dispose();

    expect(tester.takeException(), isNull);
  });

  testWidgets('form: alana tıkla → yaz → kutuyu işaretle → geri al / yinele → kaydet', (tester) async {
    ignoreWindowFocusChanges(tester);
    await pdfrxFlutterInitialize();
    final dir = Directory.systemTemp.createTempSync('pdfree_it_form_');
    final form = pw.Document()
      ..addPage(
        pw.Page(
          build: (context) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('Basvuru'),
              pw.SizedBox(height: 30),
              pw.TextField(name: 'ad', width: 260, height: 28),
              pw.SizedBox(height: 30),
              pw.Checkbox(name: 'onay', value: false, width: 24, height: 24),
            ],
          ),
        ),
      );
    final path = '${dir.path}/basvuru.pdf';
    await File(path).writeAsBytes(await form.save());

    await tester.pumpWidget(const ProviderScope(child: PdfreeApp()));
    await settle(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(HomeScreen)));
    expect(await container.read(documentControllerProvider.notifier).open(path, promptPassword: (_) async => null), isNull);
    container.read(routerProvider).push(AppRoutes.editor);
    await settle(tester, 80);
    DocumentState state() => container.read(documentControllerProvider);

    // Form şeridi görünür
    expect(find.textContaining('doldurulabilir form'), findsOneWidget);

    final engine = container.read(pdfrxEngineProvider);
    final info = await engine.readForm(state().session!.primarySourceId);
    final pageId = state().session!.pages.first.id;
    Finder field(String name) => find.byKey(ValueKey((pageId, info.byName(name).single.annotIndex)));
    expect(field('ad'), findsOneWidget);

    // Metin alanına dokun, yaz, Enter
    await tester.tap(field('ad'));
    await settle(tester, 10);
    await tester.enterText(find.byType(TextField).last, 'Ayşe Yılmaz');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester, 10);
    expect(state().session!.formValues['ad'], 'Ayşe Yılmaz');

    // Kutuyu işaretle
    await tester.tap(field('onay'));
    await settle(tester, 5);
    final yes = info.byName('onay').single.exportValue;
    expect(state().session!.formValues['onay'], yes);

    // Ctrl+Z kutuyu geri alır, Ctrl+Y yineler
    await ctrl(tester, LogicalKeyboardKey.keyZ);
    await settle(tester, 5);
    expect(state().session!.formValues['onay'], isNull);
    await ctrl(tester, LogicalKeyboardKey.keyY);
    await settle(tester, 5);
    expect(state().session!.formValues['onay'], yes);

    // Kaydet → Üzerine yaz
    await tester.tap(find.text('Kaydet').first);
    await settle(tester, 10);
    await tester.tap(find.text('Üzerine yaz'));
    for (var i = 0; i < 100 && (state().busy != null || state().isDirty); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settle(tester, 20);
    expect(state().isDirty, isFalse);

    // Kaydedilen dosyada değerler PDF'in kendi form alanlarında
    final saved = await engine.readForm(state().session!.primarySourceId);
    expect(saved.byName('ad').single.value, 'Ayşe Yılmaz');
    expect(saved.byName('onay').single.checked, isTrue);
    expect(saved.originalValue('onay'), isNot(kFormOff));
    expect(tester.takeException(), isNull);
  });

  testWidgets('resimlerden PDF: resim ekle → döndür → PDF oluştur → adsız belge düzenleyicide', (tester) async {
    ignoreWindowFocusChanges(tester);
    await pdfrxFlutterInitialize();
    final dir = Directory.systemTemp.createTempSync('pdfree_it_img_');
    final paths = <String>[];
    for (final (i, size) in [(1, (600, 400)), (2, (300, 500))]) {
      final file = File('${dir.path}/foto$i.jpg');
      final image = img.Image(width: size.$1, height: size.$2)..clear(img.ColorRgb8(40 * i, 120, 200));
      if (i == 1) {
        // Üzerinde yazı olan "fotoğraf": oluşturduktan sonra metin otomatik tanınmalı.
        image.clear(img.ColorRgb8(255, 255, 255));
        img.drawString(image, 'PDFREE 2026', font: img.arial48, x: 40, y: 160, color: img.ColorRgb8(0, 0, 0));
      }
      await file.writeAsBytes(img.encodeJpg(image, quality: 95));
      paths.add(file.path);
    }

    await tester.pumpWidget(const ProviderScope(child: PdfreeApp()));
    await settle(tester);
    // Ana ekrandaki araç kartı
    await tester.tap(find.text('Resimlerden PDF').first);
    await settle(tester, 20);
    expect(find.byType(ImagesToPdfScreen), findsOneWidget);

    final container = ProviderScope.containerOf(tester.element(find.byType(ImagesToPdfScreen)));
    // Dosya seçici penceresi yerine doğrudan ekle.
    expect(await container.read(convertControllerProvider.notifier).addFiles(paths), 0);
    await settle(tester, 20);
    expect(container.read(convertControllerProvider).items, hasLength(2));

    // İkinci sayfayı döndür
    await tester.tap(find.byTooltip('Döndür').last);
    await settle(tester, 5);
    expect(container.read(convertControllerProvider).items.last.quarterTurns, 1);

    await tester.tap(find.text('PDF oluştur'));
    DocumentState state() => container.read(documentControllerProvider);
    for (var i = 0; i < 150 && state().session == null; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settle(tester, 40);
    expect(find.byType(PdfViewer), findsOneWidget);
    expect(state().isUntitled, isTrue);
    expect(state().isDirty, isTrue, reason: 'adsız belge kaydedilene kadar değişmiş sayılır');
    expect(state().session!.pageCount, 2);
    expect(state().session!.primary.fileName, startsWith('Resimlerden PDF '));

    // Metin otomatik tanındı (aranabilir PDF seçeneği varsayılan olarak açık).
    for (var i = 0; i < 300 && !state().session!.pages.first.overlays.any((o) => o is OcrTextOverlay); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settle(tester, 10);
    final ocr = state().session!.pages.first.overlays.whereType<OcrTextOverlay>().single;
    expect(ocr.lines.map((l) => l.text).join(' '), contains('PDFREE 2026'));
    expect(state().session!.pages.last.overlays, isEmpty, reason: 'düz renkli sayfada metin yok');

    // Oluşturulan PDF: iki sayfa da yatay A4 (ikincisi dikey resim + 90°).
    final doc = await PdfDocument.openFile(state().session!.primary.path);
    for (final page in doc.pages) {
      expect(page.width, greaterThan(page.height));
    }
    await doc.dispose();
    expect(tester.takeException(), isNull);
  });
}
