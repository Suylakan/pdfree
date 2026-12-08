import 'dart:async';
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

  ProviderContainer makeContainer(FakePdfEngine engine, {FileCommitter? commit}) => ProviderContainer.test(
    overrides: [
      pdfEngineProvider.overrideWithValue(engine),
      keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
      if (commit != null) fileCommitterProvider.overrideWithValue(commit),
    ],
  );

  /// Hedef dosya başka bir uygulamada açıkmış gibi taşıma başarısız olur.
  Future<void> lockedCommit(String temp, String destination) async =>
      throw FileSystemException('Dosya kilitli', destination);

  /// Klasörde kalan geçici dışa aktarma dosyaları.
  List<String> leftoverTemps() =>
      dir.listSync().map((e) => e.path).where((path) => path.endsWith('.tmp')).toList();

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

    test('yarıda kalan sürükleme (ör. Esc) sonraki geri alma adımlarını bozmaz', () {
      final pages = state().session!.pages;
      final pageId = pages.first.id;
      const box = TextBoxOverlay(
        id: 't1',
        rect: Rect.fromLTWH(10, 10, 100, 20),
        text: 'Merhaba',
        fontSize: 12,
        color: 0xFF000000,
      );
      double left() => state().session!.pageById(pageId)!.overlays.single.bounds.left;
      controller.upsertOverlay(pageId, box);

      // 1. sürükleme kesilir: endTransientEdit hiç çağrılmaz.
      controller.beginTransientEdit();
      controller.updateTransient(
        (s) => s.upsertOverlay(pageId, s.pageById(pageId)!.overlays.single.translate(const Offset(10, 0))),
      );
      controller.deletePages({pages.last.id});

      // 2. sürükleme düzgün biter.
      controller.beginTransientEdit();
      controller.updateTransient(
        (s) => s.upsertOverlay(pageId, s.pageById(pageId)!.overlays.single.translate(const Offset(5, 0))),
      );
      controller.endTransientEdit();
      expect(left(), 25);

      controller.undo(); // yalnızca 2. sürükleme
      expect((left(), state().session!.pageCount), (20, 2));
      controller.undo(); // sayfa silme
      expect((left(), state().session!.pageCount), (20, 3));
      controller.undo(); // kesilen sürükleme kendi adımıdır
      expect((left(), state().session!.pageCount), (10, 3));
      controller.undo(); // ekleme
      expect(state().session!.pageById(pageId)!.overlays, isEmpty);
      expect(state().isDirty, isFalse);
    });

    test('bitirilmeden yeniden başlayan sürükleme yeni başlangıçtan başlar; ilki kendi adımıdır', () {
      final pageId = state().session!.pages.first.id;
      const box = TextBoxOverlay(
        id: 't1',
        rect: Rect.fromLTWH(10, 10, 100, 20),
        text: 'Merhaba',
        fontSize: 12,
        color: 0xFF000000,
      );
      double left() => state().session!.pageById(pageId)!.overlays.single.bounds.left;
      void drag(double dx) => controller.updateTransient(
        (s) => s.upsertOverlay(pageId, s.pageById(pageId)!.overlays.single.translate(Offset(dx, 0))),
      );
      controller.upsertOverlay(pageId, box);

      controller.beginTransientEdit();
      drag(10); // tanıyıcı atıldı: endTransientEdit gelmedi
      controller.beginTransientEdit();
      drag(5);
      controller.endTransientEdit();
      expect(left(), 25);

      controller.undo();
      expect(left(), 20, reason: 'yalnızca 2. sürükleme geri alınır (eski başlangıca dönülmez)');
      controller.undo();
      expect(left(), 10);
      controller.undo();
      expect(state().session!.pageById(pageId)!.overlays, isEmpty);
      expect(state().canUndo, isFalse);
    });

    test('sürükleme ortasında geri al: önce sürükleme kendi adımı olur, geri alınan odur', () {
      final pageId = state().session!.pages.first.id;
      controller.upsertOverlay(
        pageId,
        const NoteOverlay(id: 'n1', anchor: Offset(5, 5), text: 'not', color: 0xFFFFC107),
      );
      Offset anchor() => state().session!.pageById(pageId)!.overlays.single.bounds.topLeft;

      controller.beginTransientEdit();
      controller.updateTransient(
        (s) => s.upsertOverlay(pageId, s.pageById(pageId)!.overlays.single.translate(const Offset(30, 0))),
      );
      controller.undo();
      expect(anchor(), const Offset(5, 5));
      expect(state().session!.pageById(pageId)!.overlays, hasLength(1), reason: 'yalnızca taşıma geri alındı');
      controller.redo();
      expect(anchor(), const Offset(35, 5));
      controller.endTransientEdit(); // geç gelen bitiş yeni adım eklemez
      controller.undo();
      expect(anchor(), const Offset(5, 5));
    });

    test('olmayan içerik silinmek istenirse geçmişe boş adım eklenmez', () {
      final pageId = state().session!.pages.first.id;
      controller.upsertOverlay(
        pageId,
        const NoteOverlay(id: 'n1', anchor: Offset(5, 5), text: 'not', color: 0xFFFFC107),
      );
      controller.undo();
      expect(state().canRedo, isTrue);

      controller.removeOverlay(pageId, 'n1'); // artık yok
      expect(state().canRedo, isTrue, reason: 'yinele yığını korunur');
      expect(state().isDirty, isFalse);
    });

    test('yalnızca geri al / yinele geçmişinde kalan kaynak da kapatılır', () async {
      final other = await writeTestPdf(dir, name: 'ek.pdf');
      await controller.insertDocument(other, promptPassword: neverAsked);
      controller.undo(); // ek.pdf artık yalnızca yinele yığınında
      controller.close();
      await Future<void>.delayed(Duration.zero);
      expect(engine.openIds, isEmpty, reason: 'sızan PDF tutamacı kalmamalı');
      expect(engine.views, isEmpty);
    });
  });

  group('kaydetme güvenliği', () {
    DocumentState stateOf(ProviderContainer c) => c.read(documentControllerProvider);

    test('kaydetme sürerken düzenleme, kapatma ve ikinci kaydetme engellenir; ekleme beklenir', () async {
      final engine = FakePdfEngine(pageCount: 3)..exportGate = Completer<void>();
      final container = makeContainer(engine);
      final controller = container.read(documentControllerProvider.notifier);
      await controller.open(pdfPath, promptPassword: neverAsked);
      final pages = stateOf(container).session!.pages;
      controller.rotatePages({pages.first.id}, 1);

      final saving = controller.saveOverwrite();
      await Future<void>.delayed(Duration.zero);
      expect(stateOf(container).busy, DocumentBusy.saving);
      expect(controller.isSaving, isTrue);

      // Bunların hiçbiri kaydedilen sürümü değiştirmemeli ya da oturumu bozmamalı.
      controller.deletePages({pages.last.id});
      controller.undo();
      controller.beginTransientEdit();
      controller.close();
      expect(stateOf(container).session!.pageCount, 3);
      expect(stateOf(container).session!.pages.first.quarterTurns, 1);
      expect(await controller.saveTo(pdfPath), isA<SaveFailedFailure>(), reason: 'aynı anda ikinci kaydetme yok');
      final other = await writeTestPdf(dir, name: 'ek.pdf');
      final inserting = controller.insertDocument(other, promptPassword: neverAsked);

      engine.exportGate!.complete();
      expect(await saving, isNull);
      expect(await inserting, isNull);

      final state = stateOf(container);
      expect(state.busy, isNull);
      expect(state.session!.pageCount, 6, reason: 'ekleme, kaydedilen dosyaya yapıldı');
      expect(state.isDirty, isTrue);
      expect(engine.exportedPlans, hasLength(1));

      controller.close();
      await Future<void>.delayed(Duration.zero);
      expect(engine.openIds, isEmpty);
      expect(engine.views, isEmpty);
    });

    test('üzerine yazma başarısızsa şifreli belge hatırlanan şifreyle geri yüklenir, geçmiş korunur', () async {
      final engine = FakePdfEngine(pageCount: 3, password: 'gizli');
      final container = makeContainer(engine, commit: lockedCommit);
      final controller = container.read(documentControllerProvider.notifier);
      var asked = 0;
      Future<String?> prompt(PasswordRequest _) async {
        asked++;
        return 'gizli';
      }

      await controller.open(pdfPath, promptPassword: prompt);
      // Başka bir dosya da birleştirilmiş olsun: o kapatılmamalı.
      final other = await writeTestPdf(dir, name: 'ek.pdf');
      await controller.insertDocument(other, promptPassword: prompt);
      final pages = stateOf(container).session!.pages;
      controller.rotatePages({pages.first.id}, 1);
      controller.deletePages({pages[1].id});
      controller.undo(); // yinele yığını da korunmalı
      final oldView = stateOf(container).session!.viewId;

      final failure = await controller.saveOverwrite();
      expect(failure, isA<SaveFailedFailure>().having((f) => f.fileLocked, 'fileLocked', isTrue));
      expect((failure! as SaveFailedFailure).cause, isNot(isA<RecoveredCopy>()));
      expect(asked, 2, reason: 'yeniden açarken kullanıcıya tekrar sorulmaz');

      var state = stateOf(container);
      expect(state.busy, isNull);
      expect(state.session, isNotNull);
      expect(state.session!.pageCount, 6);
      expect(state.session!.pages.first.quarterTurns, 1);
      expect(state.session!.pages.first.id, pages.first.id, reason: 'sayfa kimlikleri korunur');
      expect(state.isDirty, isTrue);
      expect(state.canUndo, isTrue);
      expect(state.canRedo, isTrue);
      expect(engine.closedIds, ['fake-0'], reason: 'yalnızca hedef dosyayı tutan kaynak kapatılır');
      expect(state.session!.sources.keys, containsAll(['fake-1', 'fake-2']));
      expect(engine.views.containsKey(oldView), isFalse);
      expect(engine.views[state.session!.viewId], hasLength(6));
      expect(leftoverTemps(), isEmpty, reason: 'geçici dosya geri yüklemeden sonra silinir');

      controller.redo();
      expect(stateOf(container).session!.pageCount, 5);
      controller.undo();
      controller.undo();
      controller.undo();
      state = stateOf(container);
      expect(state.session!.pageCount, 3);
      expect(state.isDirty, isFalse, reason: 'açılış durumu hâlâ "kaydedilmiş" sayılır');
      expect(engine.views[state.session!.viewId], hasLength(3));
    });

    test('runExclusiveSave (Farklı kaydet / çıkar) sürerken düzenleme ve ikinci kaydetme engellenir', () async {
      final engine = FakePdfEngine(pageCount: 3);
      final container = makeContainer(engine);
      final controller = container.read(documentControllerProvider.notifier);
      await controller.open(pdfPath, promptPassword: neverAsked);
      final pages = stateOf(container).session!.pages;

      final gate = Completer<void>();
      final task = controller.runExclusiveSave(() async {
        await gate.future;
        return 'tamam';
      });
      expect(stateOf(container).busy, DocumentBusy.saving);
      controller.deletePages({pages.first.id});
      controller.rotatePages({pages.last.id}, 1);
      expect(stateOf(container).session!.pageCount, 3);
      expect(stateOf(container).isDirty, isFalse);
      expect(await controller.runExclusiveSave(() async => 'ikinci'), isNull);
      expect(await controller.saveOverwrite(), isA<SaveFailedFailure>());
      expect(engine.exportedPlans, isEmpty);

      gate.complete();
      expect(await task, 'tamam');
      expect(stateOf(container).busy, isNull);
      controller.deletePages({pages.first.id});
      expect(stateOf(container).session!.pageCount, 2, reason: 'kaydetme bitince düzenleme yeniden açılır');
    });

    test('kaydetme sürerken başka belge açmak kaydetmenin bitmesini bekler; tutamaç sızmaz', () async {
      final engine = FakePdfEngine(pageCount: 3)..exportGate = Completer<void>();
      final container = makeContainer(engine);
      final controller = container.read(documentControllerProvider.notifier);
      await controller.open(pdfPath, promptPassword: neverAsked);
      controller.rotatePages({stateOf(container).session!.pages.first.id}, 1);

      final saving = controller.saveOverwrite();
      final other = await writeTestPdf(dir, name: 'baska.pdf');
      final opening = controller.open(other, promptPassword: neverAsked);
      await Future<void>.delayed(Duration.zero);
      expect(stateOf(container).session!.primary.path, pdfPath, reason: 'kaydetme bitmeden oturum değişmez');

      engine.exportGate!.complete();
      expect(await saving, isNull);
      expect(await opening, isNull);
      final state = stateOf(container);
      expect(state.session!.primary.path, other);
      await Future<void>.delayed(Duration.zero);
      expect(engine.openIds, {state.session!.primarySourceId});
      expect(engine.views.keys, [state.session!.viewId]);
      expect(leftoverTemps(), isEmpty);
    });

    test('kapatılan belgeye süren birleştirme eklenmez; açtığı kaynak kapatılır', () async {
      final engine = FakePdfEngine(pageCount: 3, password: 'x');
      final container = makeContainer(engine);
      final controller = container.read(documentControllerProvider.notifier);
      await controller.open(pdfPath, promptPassword: (_) async => 'x');

      final answer = Completer<String?>();
      final other = await writeTestPdf(dir, name: 'ek.pdf');
      final inserting = controller.insertDocument(other, promptPassword: (_) => answer.future);
      await Future<void>.delayed(Duration.zero);
      expect(stateOf(container).busy, DocumentBusy.merging);

      controller.close(); // şifre sorulurken belge kapatıldı
      answer.complete('x');
      expect(await inserting, isNull);
      await Future<void>.delayed(Duration.zero);
      expect(stateOf(container).session, isNull);
      expect(stateOf(container).busy, isNull);
      expect(engine.openIds, isEmpty, reason: 'geç açılan ek dosya da kapatılmalı');
    });

    test('başarılı kaydetme yalnızca yinele geçmişinde kalan kaynakları da kapatır', () async {
      final engine = FakePdfEngine(pageCount: 3);
      final container = makeContainer(engine);
      final controller = container.read(documentControllerProvider.notifier);
      await controller.open(pdfPath, promptPassword: neverAsked);
      await controller.insertDocument(await writeTestPdf(dir, name: 'ek.pdf'), promptPassword: neverAsked);
      controller.undo(); // ek.pdf artık yalnızca yinele yığınında
      controller.rotatePages({stateOf(container).session!.pages.first.id}, 1);

      expect(await controller.saveOverwrite(), isNull);
      await Future<void>.delayed(Duration.zero);
      final state = stateOf(container);
      expect(state.isDirty, isFalse);
      expect(engine.openIds, {state.session!.primarySourceId});
      expect(engine.views.keys, [state.session!.viewId]);
    });

    test('başka yola kaydetme başarısızsa oturum ve geçmiş olduğu gibi kalır', () async {
      final engine = FakePdfEngine(pageCount: 3);
      final container = makeContainer(engine, commit: lockedCommit);
      final controller = container.read(documentControllerProvider.notifier);
      await controller.open(pdfPath, promptPassword: neverAsked);
      final before = stateOf(container).session!;
      controller.deletePages({before.pages.first.id});
      final edited = stateOf(container).session;

      final failure = await controller.saveTo('${dir.path}${Platform.pathSeparator}kopya.pdf');
      expect(failure, isA<SaveFailedFailure>());
      final state = stateOf(container);
      expect(identical(state.session, edited), isTrue, reason: 'hiçbir kaynak kapatılmadı, oturum aynı');
      expect(state.isDirty, isTrue);
      expect(state.busy, isNull);
      expect(engine.closedIds, isEmpty);
      expect(leftoverTemps(), isEmpty);
      controller.undo();
      expect(stateOf(container).session!.pageCount, 3);
    });

    test('geri yükleme de olmazsa düzenlemeler görünür bir kurtarma dosyasında korunur', () async {
      final engine = FakePdfEngine(pageCount: 3);
      final container = makeContainer(
        engine,
        commit: (temp, destination) async {
          File(destination).deleteSync(); // orijinal taşındı / silindi
          throw FileSystemException('Dosya kilitli', destination);
        },
      );
      final controller = container.read(documentControllerProvider.notifier);
      await controller.open(pdfPath, promptPassword: neverAsked);
      controller.rotatePages({stateOf(container).session!.pages.first.id}, 1);

      final failure = await controller.saveOverwrite();
      final recovered = '${dir.path}${Platform.pathSeparator}rapor (kurtarılan).pdf';
      expect(failure, isA<SaveFailedFailure>());
      final cause = (failure! as SaveFailedFailure).cause;
      expect(cause, isA<RecoveredCopy>().having((c) => c.path, 'path', recovered));
      expect(File(recovered).existsSync(), isTrue);
      expect(leftoverTemps(), isEmpty);

      final state = stateOf(container);
      expect(state.busy, isNull);
      expect(state.session!.primary.path, recovered, reason: 'kurtarılan dosyayla devam edilir');
      await Future<void>.delayed(Duration.zero);
      expect(engine.openIds, {state.session!.primarySourceId});
    });
  });
}
