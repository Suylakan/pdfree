import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfree/core/pdf/models/page_overlay.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/core/storage/key_value_store.dart';
import 'package:pdfree/features/annotate/application/editor_tools.dart';
import 'package:pdfree/features/annotate/presentation/page_overlay_layer.dart';
import 'package:pdfree/features/document/application/document_controller.dart';
import 'package:pdfree/l10n/app_localizations.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../helpers/fake_pdf_engine.dart';
import '../../helpers/pdf_fixtures.dart';

/// PDFium'suz sahte sayfa: 600×800 punto, döndürülmemiş; metni test denetler.
class _FakePage implements PdfPage {
  _FakePage({this.pageNumber = 1, this.text});

  @override
  final int pageNumber;

  /// `loadText` sonucu (null: metinsiz sayfa).
  final Future<PdfPageRawText?>? text;

  @override
  double get width => 600;

  @override
  double get height => 800;

  @override
  PdfPageRotation get rotation => PdfPageRotation.none;

  @override
  bool get isLoaded => true;

  @override
  Future<PdfPageRawText?> loadText() => text ?? Future<PdfPageRawText?>.value();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDocument implements PdfDocument {
  _FakeDocument(this.pages);

  @override
  final List<PdfPage> pages;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Kaynak belgeleri sahte belgelerle veren pdfrx motoru (katman metni buradan okur).
class _TextEngine extends PdfrxPdfEngine {
  final Map<String, PdfDocument> docs = {};

  @override
  PdfDocument? documentOf(String sourceId) => docs[sourceId];
}

/// Sayfa koordinatında üst kenarı [top] olan, 6 harflik tek satır (x: 100–160, yükseklik 12).
PdfPageRawText _line(double top) => PdfPageRawText('ABCDEF', [
  for (var i = 0; i < 6; i++) PdfRect(100.0 + i * 10, 800 - top, 110.0 + i * 10, 800 - top - 12),
]);

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('pdfree_layer_'));
  tearDown(() => dir.deleteSync(recursive: true));

  void useTallView(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<ProviderContainer> openDocument(WidgetTester tester, {PdfrxPdfEngine? pdfrx}) async {
    final container = ProviderContainer.test(
      overrides: [
        pdfEngineProvider.overrideWithValue(FakePdfEngine(pageCount: 3)),
        keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
        if (pdfrx != null) pdfrxEngineProvider.overrideWithValue(pdfrx),
      ],
    );
    await tester.runAsync(() async {
      final path = await writeTestPdf(dir);
      final failure = await container
          .read(documentControllerProvider.notifier)
          .open(path, promptPassword: (_) async => null);
      expect(failure, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });
    return container;
  }

  /// Katmanı 600×800'lük sayfa olarak sol-üste koyar. [background], pdfrx görüntüleyicisini
  /// taklit eder: katmanın bıraktığı dokunuşları o alır.
  Future<void> pumpLayer(WidgetTester tester, ProviderContainer container, {Widget? background}) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('tr'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 600,
              height: 800,
              child: Stack(
                children: [
                  Positioned.fill(child: background ?? const SizedBox()),
                  Positioned.fill(
                    child: PageOverlayLayer(page: _FakePage(), pageIndex: 0, size: const Size(600, 800)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  const box = TextBoxOverlay(
    id: 't1',
    rect: Rect.fromLTWH(200, 200, 120, 40),
    text: 'Merhaba',
    fontSize: 14,
    color: 0xFF000000,
  );

  /// Metin kutusunu ilk sayfaya ekler ve seçer. Ekranda bölge (196,196)–(324,244).
  String addSelectedBox(ProviderContainer container) {
    final pageId = container.read(editSessionProvider)!.pages[0].id;
    container.read(documentControllerProvider.notifier).upsertOverlay(pageId, box);
    container.read(overlaySelectionProvider.notifier).select(pageId, box.id);
    return pageId;
  }

  List<PageOverlay> firstPageOverlays(ProviderContainer container) =>
      container.read(editSessionProvider)!.pages[0].overlays;

  group('tutamaçlar', () {
    testWidgets('X düğmesinin ortasına dokununca içerik silinir, dokunuş görüntüleyiciye düşmez', (tester) async {
      useTallView(tester);
      final container = await openDocument(tester);
      addSelectedBox(container);
      var viewerTaps = 0;
      await pumpLayer(
        tester,
        container,
        background: GestureDetector(behavior: HitTestBehavior.opaque, onTapUp: (_) => viewerTaps++),
      );

      // X, bölgenin sağ-üst köşesine ortalanır: tam köşeye dokun.
      await tester.tapAt(const Offset(324, 196));
      await tester.pump();

      expect(viewerTaps, 0);
      expect(firstPageOverlays(container), isEmpty);
      expect(container.read(overlaySelectionProvider), isNull);
    });

    testWidgets('boyutlandırma tutamacı ortasından tutulup sürüklenebilir', (tester) async {
      useTallView(tester);
      final container = await openDocument(tester);
      addSelectedBox(container);
      await pumpLayer(tester, container);

      // Tutamaç sağ-alt köşeye ortalanır. İlk hareket eşiği aşar (yalnızca başlatır), ikincisi büyütür.
      final gesture = await tester.startGesture(const Offset(324, 244));
      await gesture.moveBy(const Offset(40, 0));
      await gesture.moveBy(const Offset(40, 0));
      await gesture.up();
      await tester.pump();

      final resized = firstPageOverlays(container).single as TextBoxOverlay;
      expect(resized.rect.width, greaterThan(box.rect.width));
      expect(resized.rect.topLeft, box.rect.topLeft);
    });

    testWidgets('sürükleme ortasında seçim kalkarsa taşıma yine TEK geri alma adımı olarak kapanır', (tester) async {
      useTallView(tester);
      final container = await openDocument(tester);
      addSelectedBox(container);
      await pumpLayer(tester, container);

      final gesture = await tester.startGesture(const Offset(260, 220));
      await gesture.moveBy(const Offset(40, 0));
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
      expect((firstPageOverlays(container).single as TextBoxOverlay).rect.left, greaterThan(200));

      // Escape'in yaptığı gibi: seçim kalkar, tanıyıcı onPanEnd çağırmadan atılır.
      container.read(overlaySelectionProvider.notifier).clear();
      await tester.pump();
      await gesture.up();
      await tester.pump();

      // Tek geri alma taşımayı geri alır; kutu (ve önceki adımlar) yerinde kalır.
      container.read(documentControllerProvider.notifier).undo();
      expect((firstPageOverlays(container).single as TextBoxOverlay).rect, box.rect);
      await tester.pump(kDoubleTapTimeout); // çift dokunma tanıyıcısının sayacı bitsin
    });
  });

  group('görüntüleyiciyle paylaşım', () {
    testWidgets('not modunda sürükleme görüntüleyiciye ulaşır (sayfa kaydırılabilir)', (tester) async {
      useTallView(tester);
      final container = await openDocument(tester);
      container.read(editorToolProvider.notifier).select(EditorTool.note);
      var viewerPans = 0;
      await pumpLayer(
        tester,
        container,
        background: GestureDetector(behavior: HitTestBehavior.opaque, onPanStart: (_) => viewerPans++),
      );

      await tester.dragFrom(const Offset(300, 500), const Offset(0, -200));
      await tester.pump();

      expect(viewerPans, greaterThan(0));
      expect(firstPageOverlays(container), isEmpty);
    });

    testWidgets('seçili olmayan içeriğin üstünden de sürükleme görüntüleyiciye ulaşır', (tester) async {
      useTallView(tester);
      final container = await openDocument(tester);
      addSelectedBox(container);
      container.read(overlaySelectionProvider.notifier).clear();
      var viewerPans = 0;
      await pumpLayer(
        tester,
        container,
        background: GestureDetector(behavior: HitTestBehavior.opaque, onPanStart: (_) => viewerPans++),
      );

      await tester.dragFrom(const Offset(260, 220), const Offset(0, 200));
      await tester.pump();

      expect(viewerPans, greaterThan(0));
      expect((firstPageOverlays(container).single as TextBoxOverlay).rect, box.rect, reason: 'kutu taşınmadı');
      await tester.pump(kDoubleTapTimeout); // çift dokunma tanıyıcısının sayacı bitsin
    });

    testWidgets('kalem modunda iki parmak (yakınlaştırma) çizgi çizmez', (tester) async {
      useTallView(tester);
      final container = await openDocument(tester);
      container.read(editorToolProvider.notifier).select(EditorTool.ink);
      await pumpLayer(tester, container);

      final first = await tester.startGesture(const Offset(200, 300), pointer: 1);
      await first.moveBy(const Offset(50, 0));
      await tester.pump();
      final second = await tester.startGesture(const Offset(400, 500), pointer: 2);
      await first.moveBy(const Offset(-30, -30));
      await second.moveBy(const Offset(30, 30));
      await tester.pump();
      await first.up();
      await second.up();
      await tester.pump();

      expect(firstPageOverlays(container), isEmpty);
    });
  });

  testWidgets('işaretleme, yuvadaki GÜNCEL kaynak sayfanın metnine yapışır; eski sonuç atılır', (tester) async {
    useTallView(tester);
    final engine = _TextEngine();
    final container = await openDocument(tester, pdfrx: engine);
    final controller = container.read(documentControllerProvider.notifier);
    final session = container.read(editSessionProvider)!;
    final firstPageText = Completer<PdfPageRawText?>();
    engine.docs[session.pages[0].sourceId] = _FakeDocument([
      _FakePage(pageNumber: 1, text: firstPageText.future),
      _FakePage(pageNumber: 2, text: Future.value(_line(400))),
      _FakePage(pageNumber: 3),
    ]);
    container.read(editorToolProvider.notifier).select(EditorTool.highlight);

    Future<double> highlightTop() async {
      await tester.dragFrom(const Offset(90, 406), const Offset(120, 0), kind: PointerDeviceKind.mouse);
      await tester.pump();
      return firstPageOverlays(container).whereType<MarkupOverlay>().single.lines.single.rect.top;
    }

    await pumpLayer(tester, container); // 1. sayfanın metni yükleniyor (henüz bitmedi)

    // Aynı yuvaya (sıra 0) kaynak sayfa 2 gelir; eski sayfanın sonucu geç gelir.
    controller.deletePages({session.pages[0].id});
    await tester.pump();
    firstPageText.complete(_line(100));
    await tester.pump();
    expect(await highlightTop(), closeTo(400, 0.01));

    // Geri al ×2: vurgu kalkar, silinen sayfa yuvaya döner → onun metni kullanılır.
    controller
      ..undo()
      ..undo();
    await tester.pump();
    await tester.pump();
    expect(await highlightTop(), closeTo(100, 0.01));
  });

  testWidgets('dar harfle ("I") biten seçim atılmaz; altı çizgi harfin yönünü izler', (tester) async {
    useTallView(tester);
    final engine = _TextEngine();
    final container = await openDocument(tester, pdfrx: engine);
    (container.read(pdfEngineProvider) as FakePdfEngine).glyphTurns = {
      0: [2, 2, 2],
    };
    final session = container.read(editSessionProvider)!;
    engine.docs[session.pages[0].sourceId] = _FakeDocument([
      _FakePage(
        text: Future.value(
          PdfPageRawText('ABI', const [
            PdfRect(150, 700, 160, 690),
            PdfRect(140, 700, 150, 690),
            PdfRect(138.1, 700, 139, 690),
          ]),
        ),
      ),
    ]);
    container.read(editorToolProvider.notifier).select(EditorTool.underline);
    await pumpLayer(tester, container);
    await tester.pump();

    await tester.dragFrom(const Offset(158, 105), const Offset(-40, 0), kind: PointerDeviceKind.mouse);
    await tester.pump();

    final line = firstPageOverlays(container).whereType<MarkupOverlay>().single.lines.single;
    expect(line.quarterTurns, 2);
    expect(line.rect.left, closeTo(138.1, 0.01));

    // Yalnızca dar harf seçilse de işaretlenir.
    container.read(documentControllerProvider.notifier).undo();
    await tester.pump();
    await tester.dragFrom(const Offset(138.5, 105), const Offset(-60, 0), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(firstPageOverlays(container).whereType<MarkupOverlay>(), hasLength(1));
  });
}
