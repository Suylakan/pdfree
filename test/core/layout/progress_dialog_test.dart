import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfree/core/layout/progress_dialog.dart';
import 'package:pdfree/l10n/app_localizations.dart';

void main() {
  Future<BuildContext> host(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('tr'),
        home: Builder(
          builder: (c) {
            context = c;
            return const Scaffold(body: Text('ana'));
          },
        ),
      ),
    );
    return context;
  }

  testWidgets('üstüne başka pencere açılırsa iş bitince yalnızca ilerleme penceresi kapanır', (tester) async {
    final context = await host(tester);
    final work = Completer<int>();
    final result = runWithProgressDialog<int>(
      context,
      message: ValueNotifier('Çalışıyor'),
      progress: ValueNotifier<double?>(0.5),
      task: () => work.future,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Çalışıyor'), findsOneWidget);

    showDialog<void>(context: context, builder: (_) => const AlertDialog(title: Text('Kaydedilsin mi?')));
    await tester.pump(const Duration(milliseconds: 300));
    work.complete(42);
    expect(await result, 42);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Çalışıyor'), findsNothing);
    expect(find.text('Kaydedilsin mi?'), findsOneWidget, reason: 'soru penceresi yanlışlıkla kapanmaz');
    expect(tester.takeException(), isNull);
  });

  testWidgets('kısa işte pencere hiç açılmaz; hata çağırana ulaşır', (tester) async {
    final context = await host(tester);
    await expectLater(
      runWithProgressDialog<void>(
        context,
        message: ValueNotifier('Çalışıyor'),
        progress: null,
        task: () async => throw StateError('hata'),
      ),
      throwsStateError,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Çalışıyor'), findsNothing);
  });

  testWidgets('İptal bir kez basılır ve bildirilir', (tester) async {
    final context = await host(tester);
    final work = Completer<void>();
    final cancelled = ValueNotifier(false);
    unawaited(
      runWithProgressDialog<void>(
        context,
        message: ValueNotifier('Çalışıyor'),
        progress: null,
        cancelled: cancelled,
        task: () => work.future,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(TextButton));
    await tester.pump();
    expect(cancelled.value, isTrue);
    expect(tester.widget<TextButton>(find.byType(TextButton)).onPressed, isNull);
    work.complete();
    await tester.pumpAndSettle();
    expect(find.text('Çalışıyor'), findsNothing);
  });
}
