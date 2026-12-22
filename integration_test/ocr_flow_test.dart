import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfree/app/app.dart';
import 'package:pdfree/app/router.dart';
import 'package:pdfree/core/pdf/models/page_overlay.dart';
import 'package:pdfree/features/document/application/document_controller.dart';
import 'package:pdfree/features/home/presentation/home_screen.dart';
import 'package:pdfrx/pdfrx.dart';

import '../test/helpers/window_focus.dart';

/// Uçtan uca: yalnızca resimden oluşan (metinsiz) PDF → Metni tanı → Üzerine yaz →
/// kaydedilen dosyada Türkçe metin aranabilir / çıkarılabilir.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle(WidgetTester tester, [int frames = 30]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Metni RESİM olarak içeren PDF (taranmış belge gibi; seçilebilir metin yok).
  Future<String> scannedPdf(Directory dir) async {
    const width = 1240;
    const height = 1754; // A4, 150 dpi
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(const Color(0xFFFFFFFF), BlendMode.src);
    const lines = ['DİLEKÇE', 'Kırklareli Üniversitesi Öğrenci İşleri Daire Başkanlığına', 'Öğrenci belgemin verilmesini arz ederim.'];
    for (var i = 0; i < lines.length; i++) {
      final painter = TextPainter(
        text: TextSpan(
          text: lines[i],
          style: TextStyle(fontFamily: 'NotoSans', fontSize: i == 0 ? 44 : 30, color: const Color(0xFF111111)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, Offset(120, 200.0 + i * 90));
    }
    final image = await recorder.endRecording().toImage(width, height);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    final doc = pw.Document()
      ..addPage(
        pw.Page(
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill),
        ),
      );
    final path = '${dir.path}/tarama.pdf';
    await File(path).writeAsBytes(await doc.save());
    return path;
  }

  testWidgets('metinsiz PDF: Metni tanı → kaydet → aranabilir', (tester) async {
    ignoreWindowFocusChanges(tester);
    await pdfrxFlutterInitialize();
    final dir = Directory.systemTemp.createTempSync('pdfree_it_ocr_');
    final path = (await tester.runAsync(() => scannedPdf(dir)))!;

    await tester.pumpWidget(const ProviderScope(child: PdfreeApp()));
    await settle(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(HomeScreen)));
    expect(await container.read(documentControllerProvider.notifier).open(path, promptPassword: (_) async => null), isNull);
    container.read(routerProvider).push(AppRoutes.editor);
    await settle(tester, 60);
    DocumentState state() => container.read(documentControllerProvider);

    // Kaydedilmemiş belgede hiç metin yok
    final before = await PdfDocument.openFile(path);
    expect((await before.pages.first.loadStructuredText(ensureLoaded: true)).fullText.trim(), isEmpty);
    await before.dispose();

    // Menüden: ⋮ → Metni tanı (OCR)… → Tanı
    await tester.tap(find.byTooltip('Diğer işlemler'));
    await settle(tester, 5);
    await tester.tap(find.text('Metni tanı (OCR)…'));
    await settle(tester, 10);
    await tester.tap(find.text('Tanı'));
    for (var i = 0; i < 300 && !state().session!.pages.first.overlays.any((o) => o is OcrTextOverlay); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settle(tester, 10);
    final layer = state().session!.pages.first.overlays.whereType<OcrTextOverlay>().single;
    final recognized = layer.lines.map((l) => l.text).join('\n');
    // ignore: avoid_print
    print('Tanınan: ${recognized.replaceAll('\n', ' | ')}');
    // Büyük puntolu tümü-büyük başlıkta model İ'nin noktasını bazen kaçırıyor (bilinen sınır).
    expect(recognized, matches(RegExp('D[İI]LEKÇE')));
    expect(recognized, contains('Öğrenci'));
    expect(state().isDirty, isTrue);
    expect(find.textContaining('satır tanındı'), findsOneWidget);

    // Kaydet → Üzerine yaz
    await tester.tap(find.text('Kaydet').first);
    await settle(tester, 10);
    await tester.tap(find.text('Üzerine yaz'));
    for (var i = 0; i < 150 && (state().busy != null || state().isDirty); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settle(tester, 20);
    expect(state().isDirty, isFalse);

    // Kaydedilen dosyada metin var (arama / kopyalama çalışır).
    final saved = await PdfDocument.openFile(path);
    final text = (await saved.pages.first.loadStructuredText(ensureLoaded: true)).fullText;
    await saved.dispose();
    expect(text, contains('Öğrenci belgemin verilmesini'));
    expect(text, contains('Kırklareli'));
    expect(tester.takeException(), isNull);

    // ⋮ → Tanınan metni göster → Tümünü kopyala
    await tester.tap(find.byTooltip('Diğer işlemler'));
    await settle(tester, 5);
    await tester.tap(find.text('Metni göster ve kopyala'));
    await settle(tester, 10);
    expect(find.textContaining('Öğrenci belgemin verilmesini arz ederim.'), findsOneWidget);
    await tester.tap(find.text('Tümünü kopyala'));
    await settle(tester, 5);
    expect(find.text('Metin panoya kopyalandı'), findsOneWidget);
  });
}
