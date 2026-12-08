import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/core/storage/key_value_store.dart';
import 'package:pdfree/features/document/application/document_controller.dart';
import 'package:pdfree/features/document/presentation/widgets/page_thumbnail.dart';
import 'package:pdfree/features/pages/presentation/page_organizer.dart';
import 'package:pdfree/l10n/app_localizations.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../helpers/fake_pdf_engine.dart';
import '../../helpers/pdf_fixtures.dart';

/// Sayfasız sahte belge: küçük resimler boş kalır (PDFium gerekmez).
class _EmptyDocument extends Fake implements PdfDocument {
  @override
  List<PdfPage> get pages => const [];

  @override
  Stream<PdfDocumentEvent> get events => const Stream.empty();
}

void main() {
  /// Sahte motorla [pageCount] sayfalık bir oturum açar.
  Future<ProviderContainer> openSession(WidgetTester tester, {int pageCount = 3}) async {
    final container = ProviderContainer.test(
      overrides: [
        pdfEngineProvider.overrideWithValue(FakePdfEngine(pageCount: pageCount)),
        keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
      ],
    );
    await tester.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync('pdfree_org_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = await writeTestPdf(dir, pageCount: pageCount);
      final failure = await container
          .read(documentControllerProvider.notifier)
          .open(path, promptPassword: (_) async => null);
      expect(failure, isNull);
      // "Son açılanlar" kaydı arka planda biter.
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    return container;
  }

  /// Düzenleyici ekranı gibi: üstte `autofocus` ile odağı zaten almış bir Focus var.
  Widget host(ProviderContainer container, PdfDocument document, {required bool organizer, VoidCallback? onDone}) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('tr'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Focus(
            autofocus: true,
            child: organizer
                ? PageOrganizer(
                    document: document,
                    onInsertPdf: (_) {},
                    onExtract: (_) {},
                    onDone: onDone ?? () {},
                  )
                : const SizedBox.expand(),
          ),
        ),
      ),
    );
  }

  List<int> order(ProviderContainer container) =>
      container.read(editSessionProvider)!.pages.map((p) => p.sourceIndex).toList();

  testWidgets('kısayollar odak başka yerdeyken de çalışır: Ctrl+A, Esc, Delete', (tester) async {
    final container = await openSession(tester);
    final document = _EmptyDocument();
    var done = 0;

    // Önce dış Focus odağı alır, sonra düzenleyici açılır (gerçek akıştaki gibi).
    await tester.pumpWidget(host(container, document, organizer: false));
    await tester.pump();
    await tester.pumpWidget(host(container, document, organizer: true, onDone: () => done++));
    await tester.pump();

    final l10n = AppLocalizations.of(tester.element(find.byType(PageOrganizer)));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.text(l10n.pagesSelected(3)), findsOneWidget, reason: 'Ctrl+A tüm sayfaları seçer');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text(l10n.pagesDragHint), findsOneWidget, reason: 'Esc önce seçimi temizler');
    expect(done, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(done, 1, reason: 'seçim yokken Esc düzenleyiciden çıkar');

    await tester.tap(find.byType(PageThumbnail).first);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(order(container), [1, 2], reason: 'Delete seçili sayfayı siler');
  });

  group('sürükle-bırak konumu imlece göre', () {
    Future<void> drag(WidgetTester tester, Offset from, Offset to) async {
      final gesture = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await tester.pump();
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.moveTo(to);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    }

    testWidgets(
      'sağ kenarından tutulan sayfa son sayfanın sağ yarısına bırakılınca sona gider',
      (tester) async {
        final container = await openSession(tester);
        await tester.pumpWidget(host(container, _EmptyDocument(), organizer: true));
        await tester.pump();

        final first = tester.getRect(find.byType(PageThumbnail).at(0));
        final last = tester.getRect(find.byType(PageThumbnail).at(2));
        await drag(
          tester,
          Offset(first.right - 4, first.center.dy),
          Offset(last.left + last.width * 0.75, last.center.dy),
        );

        expect(order(container), [1, 2, 0]);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets(
      'sol kenarından tutulan sayfa ilk sayfanın sol yarısına bırakılınca başa gider',
      (tester) async {
        final container = await openSession(tester);
        await tester.pumpWidget(host(container, _EmptyDocument(), organizer: true));
        await tester.pump();

        final first = tester.getRect(find.byType(PageThumbnail).at(0));
        final last = tester.getRect(find.byType(PageThumbnail).at(2));
        await drag(
          tester,
          Offset(last.left + 4, last.center.dy),
          Offset(first.left + first.width * 0.25, first.center.dy),
        );

        expect(order(container), [2, 0, 1]);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  });
}
