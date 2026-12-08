import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfree/app/app.dart';
import 'package:pdfree/app/router.dart';
import 'package:pdfree/core/pdf/models/page_overlay.dart';
import 'package:pdfree/features/document/application/document_controller.dart';
import 'package:pdfree/features/home/presentation/home_screen.dart';
import 'package:pdfree/features/pages/presentation/page_organizer.dart';
import 'package:pdfrx/pdfrx.dart';

import '../test/helpers/pdf_fixtures.dart';

/// Gerçek uygulamayı gerçek pencerede ve gerçek PDFium ile süren uçtan uca senaryo.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle(WidgetTester tester, [int frames = 30]) async {
    // PdfViewer sürekli küçük animasyonlar yapabildiği için pumpAndSettle yerine sabit kare.
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('aç → çiz → geri al → sayfa döndür → metin ekle → üzerine kaydet', (tester) async {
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
    await tester.tap(find.byTooltip('Kalem'));
    await settle(tester, 5);
    final viewer = tester.getRect(find.byType(PdfViewer));
    await tester.dragFrom(viewer.center - const Offset(80, 120), const Offset(160, 60));
    await settle(tester, 5);
    expect(overlayCount(), 1, reason: 'çizim eklenmeli');
    expect(state().isDirty, isTrue);

    // Ctrl+Z ile geri al
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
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
}
