import 'dart:io';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/errors/app_failure.dart';
import 'package:pdfree/core/pdf/models/page_overlay.dart';
import 'package:pdfree/core/pdf/pdf_engine.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/core/storage/key_value_store.dart';
import 'package:pdfree/features/document/application/document_controller.dart';
import 'package:pdfree/features/home/application/recent_files_controller.dart';

import '../../helpers/fake_pdf_engine.dart';
import '../../helpers/pdf_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late String pdfPath;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('pdfree_doc_');
    pdfPath = await writeTestPdf(dir, name: 'rapor.pdf');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  ProviderContainer makeContainer(FakePdfEngine engine) => ProviderContainer.test(
    overrides: [
      pdfEngineProvider.overrideWithValue(engine),
      keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
    ],
  );

  Future<String?> neverAsked(PasswordRequest _) async => fail('Şifre sorulmamalıydı');

  group('açma', () {
    test('geçerli PDF açılınca oturum ve görünüm oluşur, son açılanlara eklenir', () async {
      final engine = FakePdfEngine(pageCount: 7);
      final container = makeContainer(engine);
      final controller = container.read(documentControllerProvider.notifier);

      expect(await controller.open(pdfPath, promptPassword: neverAsked), isNull);

      final state = container.read(documentControllerProvider);
      expect(state.session!.pageCount, 7);
      expect(state.isDirty, isFalse);
      expect(state.canUndo, isFalse);
      expect(engine.views[state.session!.viewId], hasLength(7), reason: 'görünüm belgesi dolduruldu');

      await Future<void>.delayed(Duration.zero);
      final recent = await container.read(recentFilesControllerProvider.future);
      expect(recent.single.path, pdfPath);
    });

    test('olmayan dosya → FileNotFoundFailure', () async {
      final container = makeContainer(FakePdfEngine());
      final failure = await container
          .read(documentControllerProvider.notifier)
          .open('${dir.path}/yok.pdf', promptPassword: neverAsked);
      expect(failure, isA<FileNotFoundFailure>());
      expect(container.read(documentControllerProvider).session, isNull);
    });

    test('PDF olmayan dosya motora hiç gönderilmez', () async {
      final engine = FakePdfEngine();
      final container = makeContainer(engine);
      final fake = File('${dir.path}/resim.pdf')..writeAsStringSync('PDF değil');
      final failure = await container.read(documentControllerProvider.notifier).open(fake.path, promptPassword: neverAsked);
      expect(failure, isA<NotAPdfFailure>());
      expect(engine.openedIds, isEmpty);
    });

    test('şifreli belge: yanlış sonra doğru şifre', () async {
      final engine = FakePdfEngine(password: 'gizli');
      final container = makeContainer(engine);
      final answers = ['yanlis', 'gizli'];
      final failure = await container
          .read(documentControllerProvider.notifier)
          .open(pdfPath, promptPassword: (_) async => answers.removeAt(0));
      expect(failure, isNull);
      expect(engine.passwordRequests.map((r) => r.isRetry), [false, true]);
    });

    test('şifre iptal edilirse PasswordCancelledFailure', () async {
      final container = makeContainer(FakePdfEngine(password: 'x'));
      final failure = await container
          .read(documentControllerProvider.notifier)
          .open(pdfPath, promptPassword: (_) async => null);
      expect(failure, isA<PasswordCancelledFailure>());
      expect(container.read(documentControllerProvider).session, isNull);
    });

    test('ikinci belge açılınca ilki ve görünümü kapatılır', () async {
      final engine = FakePdfEngine();
      final container = makeContainer(engine);
      final controller = container.read(documentControllerProvider.notifier);
      await controller.open(pdfPath, promptPassword: neverAsked);
      final firstView = container.read(documentControllerProvider).session!.viewId;
      await controller.open(await writeTestPdf(dir, name: 'ikinci.pdf'), promptPassword: neverAsked);
      await Future<void>.delayed(Duration.zero); // kapatma, ekran güncellendikten sonra yapılır
      expect(engine.closedIds, ['fake-0']);
      expect(engine.views.containsKey(firstView), isFalse);

      controller.close();
      await Future<void>.delayed(Duration.zero);
      expect(container.read(documentControllerProvider).session, isNull);
      expect(engine.closedIds, ['fake-0', 'fake-1']);
    });
  });

  group('düzenleme ve geri al / yinele', () {
    late FakePdfEngine engine;
    late ProviderContainer container;
    late DocumentController controller;

    setUp(() async {
      engine = FakePdfEngine(pageCount: 3);
      container = makeContainer(engine);
      controller = container.read(documentControllerProvider.notifier);
      await controller.open(pdfPath, promptPassword: neverAsked);
    });

    DocumentState state() => container.read(documentControllerProvider);

    test('silme görünüme anında yansır, geri alınır ve yinelenir', () {
      final first = state().session!.pages.first.id;
      controller.deletePages({first});
      expect(state().session!.pageCount, 2);
      expect(engine.views[state().session!.viewId], hasLength(2));
      expect(state().isDirty, isTrue);
      expect(state().canUndo, isTrue);

      controller.undo();
      expect(state().session!.pageCount, 3);
      expect(state().isDirty, isFalse, reason: 'kaydedilmiş hâle geri dönüldü');
      expect(engine.views[state().session!.viewId], hasLength(3));

      controller.redo();
      expect(state().session!.pageCount, 2);
      expect(state().canRedo, isFalse);
    });

    test('sürekli düzenleme (sürükleme) tek bir geri alma adımı oluşturur', () {
      final pageId = state().session!.pages.first.id;
      const box = TextBoxOverlay(
        id: 't1',
        rect: Rect.fromLTWH(10, 10, 100, 20),
        text: 'Merhaba',
        fontSize: 12,
        color: 0xFF000000,
      );
      controller.upsertOverlay(pageId, box);

      controller.beginTransientEdit();
      for (var i = 0; i < 10; i++) {
        controller.updateTransient(
          (s) => s.upsertOverlay(pageId, s.pageById(pageId)!.overlays.single.translate(const Offset(1, 0))),
        );
      }
      controller.endTransientEdit();
      expect(state().session!.pageById(pageId)!.overlays.single.bounds.left, 20);

      controller.undo(); // taşımanın tamamı tek adımda geri alınır
      expect(state().session!.pageById(pageId)!.overlays.single.bounds.left, 10);
      controller.undo(); // ekleme geri alınır
      expect(state().session!.pageById(pageId)!.overlays, isEmpty);
    });

    test('kaydetme: dışa aktarılır, dosya değişir, kaydedilen dosyayla temiz oturum başlar', () async {
      final pageId = state().session!.pages.first.id;
      controller.rotatePages({pageId}, 1);
      final failure = await controller.saveOverwrite();
      expect(failure, isNull);
      expect(engine.exportedPlans.single.pages.first.quarterTurns, 1);
      expect(state().isDirty, isFalse);
      expect(state().canUndo, isFalse);
      expect(state().session!.primary.path, pdfPath);
    });

    test('başka belge ekleme (birleştirme) geri alınabilir', () async {
      final other = await writeTestPdf(dir, name: 'ek.pdf');
      await controller.insertDocument(other, promptPassword: neverAsked, index: 1);
      expect(state().session!.pageCount, 6);
      expect(state().session!.sources, hasLength(2));
      controller.undo();
      expect(state().session!.pageCount, 3);
    });
  });
}
