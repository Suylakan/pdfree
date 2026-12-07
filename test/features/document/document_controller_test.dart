import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/errors/app_failure.dart';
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

  test('geçerli PDF açılınca oturum oluşur ve son açılanlara eklenir', () async {
    final engine = FakePdfEngine(pageCount: 7);
    final container = makeContainer(engine);
    final controller = container.read(documentControllerProvider.notifier);

    final failure = await controller.open(pdfPath, promptPassword: neverAsked);

    expect(failure, isNull);
    final session = container.read(documentControllerProvider)!;
    expect(session.pageCount, 7);
    expect(session.primary.fileName, 'rapor.pdf');

    await Future<void>.delayed(Duration.zero); // son dosyalar kaydı async
    final recent = await container.read(recentFilesControllerProvider.future);
    expect(recent.single.path, pdfPath);
    expect(recent.single.pageCount, 7);
  });

  test('olmayan dosya → FileNotFoundFailure, oturum açılmaz', () async {
    final container = makeContainer(FakePdfEngine());
    final failure = await container
        .read(documentControllerProvider.notifier)
        .open('${dir.path}/yok.pdf', promptPassword: neverAsked);
    expect(failure, isA<FileNotFoundFailure>());
    expect(container.read(documentControllerProvider), isNull);
  });

  test('PDF olmayan dosya motora hiç gönderilmez', () async {
    final engine = FakePdfEngine();
    final container = makeContainer(engine);
    final fake = File('${dir.path}/resim.pdf')..writeAsStringSync('PNG değil, PDF hiç değil');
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
    expect(container.read(documentControllerProvider)!.primary.isEncrypted, isTrue);
  });

  test('şifre iptal edilirse önceki belge açık kalır', () async {
    final container = makeContainer(FakePdfEngine());
    await container.read(documentControllerProvider.notifier).open(pdfPath, promptPassword: neverAsked);
    final before = container.read(documentControllerProvider);

    // Aynı container'da şifreli motor yerine iptal eden bir istem kullan
    final lockedContainer = makeContainer(FakePdfEngine(password: 'x'));
    final failure = await lockedContainer
        .read(documentControllerProvider.notifier)
        .open(pdfPath, promptPassword: (_) async => null);

    expect(failure, isA<PasswordCancelledFailure>());
    expect(lockedContainer.read(documentControllerProvider), isNull);
    expect(container.read(documentControllerProvider), same(before));
  });

  test('ikinci belge açılınca ilki kapatılır; close() oturumu bitirir', () async {
    final engine = FakePdfEngine();
    final container = makeContainer(engine);
    final controller = container.read(documentControllerProvider.notifier);

    await controller.open(pdfPath, promptPassword: neverAsked);
    final secondPath = await writeTestPdf(dir, name: 'ikinci.pdf');
    await controller.open(secondPath, promptPassword: neverAsked);
    expect(engine.closedIds, ['fake-0']);
    expect(container.read(documentControllerProvider)!.primary.fileName, 'ikinci.pdf');

    controller.close();
    expect(container.read(documentControllerProvider), isNull);
    expect(engine.closedIds, ['fake-0', 'fake-1']);
  });

  test('motor beklenmeyen hata verirse OpenFailedFailure döner', () async {
    final container = makeContainer(FakePdfEngine(errorToThrow: StateError('bozuk xref')));
    final failure = await container.read(documentControllerProvider.notifier).open(pdfPath, promptPassword: neverAsked);
    expect(failure, isA<OpenFailedFailure>());
  });
}
