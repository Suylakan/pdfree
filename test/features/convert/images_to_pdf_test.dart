import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/features/convert/application/convert_pdf_builder.dart';
import 'package:pdfree/features/convert/domain/convert_item.dart';
import 'package:pdfree/features/convert/domain/convert_layout.dart';
import 'package:pdfree/features/convert/presentation/images_to_pdf_screen.dart';
import 'package:pdfree/features/scan/application/scan_models.dart';
import 'package:pdfree/l10n/app_localizations.dart';
import 'package:pdfrx/pdfrx.dart';

/// Resimlerden PDF: sayfa düzeni, liste işlemleri, gerçek motorla üretim ve ekran.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('sayfa düzeni', () {
    test('A4: dikey resim dikey sayfada, yatay resim yatay sayfada; oran korunur, ortalanır', () {
      final portrait = layoutImagePage(const Size(1000, 2000), const ConvertOptions());
      expect(portrait.pageSize, const Size(595.28, 841.89));
      expect(portrait.imageRect.height, closeTo(841.89, 0.01));
      expect(portrait.imageRect.width / portrait.imageRect.height, closeTo(0.5, 1e-6));
      expect(portrait.imageRect.center.dx, closeTo(595.28 / 2, 0.01));

      final landscape = layoutImagePage(const Size(3000, 2000), const ConvertOptions());
      expect(landscape.pageSize, const Size(841.89, 595.28));
      expect(landscape.imageRect.width / landscape.imageRect.height, closeTo(1.5, 1e-6));
    });

    test('kenar boşluğu resmi kutunun içinde tutar; Letter boyutu doğru', () {
      final layout = layoutImagePage(
        const Size(800, 600),
        const ConvertOptions(pageSize: ConvertPageSize.letter, margin: ConvertMargin.normal),
      );
      expect(layout.pageSize, const Size(792, 612));
      final box = Rect.fromLTWH(36, 36, 792 - 72, 612 - 72);
      expect(box.contains(layout.imageRect.topLeft + const Offset(0.01, 0.01)), isTrue);
      expect(box.contains(layout.imageRect.bottomRight - const Offset(0.01, 0.01)), isTrue);
    });

    test('resme uy: uzun kenar 842 pt, resim boşluk kutusunu tam doldurur', () {
      final layout = layoutImagePage(
        const Size(1200, 1600),
        const ConvertOptions(pageSize: ConvertPageSize.fitImage, margin: ConvertMargin.narrow),
      );
      expect(layout.pageSize.height, closeTo(842, 0.01));
      expect(layout.imageRect, Rect.fromLTRB(18, 18, layout.pageSize.width - 18, 842 - 18));
      expect(layout.imageRect.width / layout.imageRect.height, closeTo(0.75, 1e-6));
    });

    test('döndürülmüş boyut', () {
      expect(rotatedSize(const Size(3, 4), 1), const Size(4, 3));
      expect(rotatedSize(const Size(3, 4), 2), const Size(3, 4));
    });
  });

  group('liste', () {
    ConvertItem item(String id) => ConvertItem(id: id, path: '/$id.jpg', width: 100, height: 200);

    test('ekle, taşı, döndür, kaldır', () {
      var state = const ConvertState().added([item('a'), item('b'), item('c')]);
      expect(state.items.map((i) => i.id), ['a', 'b', 'c']);
      state = state.moved(0, 2);
      expect(state.items.map((i) => i.id), ['b', 'c', 'a']);
      state = state.rotated('c').rotated('c', -2);
      expect(state.itemById('c')!.quarterTurns, 3);
      expect(state.itemById('c')!.displaySize, const Size(200, 100));
      state = state.removed('b');
      expect(state.items.map((i) => i.id), ['c', 'a']);
      expect(state.hasCameraPages, isFalse);
    });

    test('kırpma ya da filtre "düzenlendi" sayılır; döndürme sayılmaz', () {
      final base = item('x');
      expect(base.copyWith(quarterTurns: 1).isEdited, isFalse);
      expect(base.copyWith(filter: ScanFilter.grayscale).isEdited, isTrue);
      expect(base.copyWith(quad: const ScanQuad((x: 0.1, y: 0), (x: 1, y: 0), (x: 1, y: 1), (x: 0, y: 1))).isEdited, isTrue);
    });
  });

  group('gerçek motorla PDF', () {
    late Directory dir;

    setUpAll(() async {
      dir = Directory.systemTemp.createTempSync('pdfree_convert_');
      Pdfrx.cacheDirectoryPath = dir.path;
      await pdfrxFlutterInitialize();
    });
    tearDownAll(() => dir.deleteSync(recursive: true));

    test('iki resimden (JPEG + PNG, biri döndürülmüş) iki sayfalık PDF oluşur', () async {
      final jpeg = img.encodeJpg(img.Image(width: 400, height: 300)..clear(img.ColorRgb8(200, 60, 40)), quality: 90);
      final png = img.encodePng(img.Image(width: 200, height: 400)..clear(img.ColorRgb8(30, 90, 200)));
      final engine = PdfrxPdfEngine();
      addTearDown(engine.closeAll);
      final out = '${dir.path}/resimler.pdf';
      await createImagesPdf(
        engine: engine,
        pages: [
          () => prepareConvertAsset(jpeg), // yatay → yatay A4
          () => prepareConvertAsset(png, quarterTurns: 1), // dikey + 90° → yatay A4
        ],
        options: const ConvertOptions(),
        destination: out,
      );

      final doc = await PdfDocument.openFile(out);
      addTearDown(doc.dispose);
      expect(doc.pages.length, 2);
      for (final page in doc.pages) {
        expect(page.width, closeTo(841.89, 0.5));
        expect(page.height, closeTo(595.28, 0.5));
      }
      // Resim gerçekten çiziliyor: sayfanın ortası resmin rengi.
      final image = await doc.pages[0].render(width: 84, height: 60, fullWidth: 84, fullHeight: 60);
      final px = image!.pixels;
      final center = ((30 * 84) + 42) * 4; // BGRA
      expect(px[center + 2], greaterThan(150), reason: 'kırmızı');
      expect(px[center], lessThan(100), reason: 'mavi az');
      image.dispose();
    });
  });

  group('ekran', () {
    Future<void> pumpScreen(WidgetTester tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            locale: Locale('tr'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ImagesToPdfScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('boş durumda yönlendirme görünür, "PDF oluştur" pasif', (tester) async {
      await pumpScreen(tester);
      expect(find.text('Başlamak için resim ekleyin ya da belge tarayın.'), findsOneWidget);
      final create = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'PDF oluştur'));
      expect(create.onPressed, isNull);
      expect(find.text('Resim ekle'), findsOneWidget);
    });
  });
}
