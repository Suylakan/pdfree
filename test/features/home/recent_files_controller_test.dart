import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdfree/core/files/file_picker_service.dart';
import 'package:pdfree/core/storage/key_value_store.dart';
import 'package:pdfree/features/home/application/recent_files_controller.dart';

/// Mobil davranışı taklit eder; eklentiye gitmeden temizleme çağrılarını sayar.
class _MobileCopies extends PickerCopies {
  _MobileCopies() : super(enabled: true);

  int clearAllCalls = 0;

  @override
  Future<void> clearAll() async => clearAllCalls++;
}

void main() {
  late InMemoryKeyValueStore store;

  ProviderContainer makeContainer() =>
      ProviderContainer.test(overrides: [keyValueStoreProvider.overrideWithValue(store)]);

  setUp(() => store = InMemoryKeyValueStore());

  test('kaydedilen dosyalar yeni oturumda (uygulama yeniden açılınca) geri gelir', () async {
    final first = makeContainer();
    await first.read(recentFilesControllerProvider.future);
    final controller = first.read(recentFilesControllerProvider.notifier)..clock = () => DateTime(2026, 12, 7);
    await controller.recordOpened(path: '/belgeler/a.pdf', name: 'a.pdf', pageCount: 12);
    await controller.recordOpened(path: '/belgeler/b.pdf', name: 'b.pdf', pageCount: 3);

    final second = makeContainer();
    final loaded = await second.read(recentFilesControllerProvider.future);
    expect(loaded.map((f) => f.name), ['b.pdf', 'a.pdf']);
    expect(loaded.last.pageCount, 12);
    expect(loaded.last.fileSize, isNull, reason: 'masaüstünde boyut tutulmaz');
  });

  test('remove ve clear listeyi günceller ve kalıcı hale getirir', () async {
    final container = makeContainer();
    await container.read(recentFilesControllerProvider.future);
    final controller = container.read(recentFilesControllerProvider.notifier);
    await controller.recordOpened(path: '/a.pdf', name: 'a.pdf');
    await controller.recordOpened(path: '/b.pdf', name: 'b.pdf');

    await controller.remove('/a.pdf');
    expect(container.read(recentFilesControllerProvider).value!.map((f) => f.path), ['/b.pdf']);

    await controller.clear();
    expect(container.read(recentFilesControllerProvider).value, isEmpty);
    expect(await makeContainer().read(recentFilesControllerProvider.future), isEmpty);
  });

  group('mobil seçici kopyaları', () {
    const uuid1 = '11111111-1111-4111-8111-111111111111';
    const uuid2 = '22222222-2222-4222-8222-222222222222';
    const uuid3 = '33333333-3333-4333-8333-333333333333';

    late Directory dir;
    late _MobileCopies copies;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('pdfree_recent_');
      copies = _MobileCopies();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    ProviderContainer mobileContainer() => ProviderContainer.test(
      overrides: [keyValueStoreProvider.overrideWithValue(store), pickerCopiesProvider.overrideWithValue(copies)],
    );

    /// Seçicinin `<önbellek>/file_picker/<UUID>/<ad>` biçimindeki kopyası.
    String pick(String uuid, String name, String content) {
      final file = File(p.join(dir.path, 'file_picker', uuid, name))..parent.createSync(recursive: true);
      file.writeAsStringSync(content);
      return file.path;
    }

    Future<RecentFilesController> ready(ProviderContainer container) async {
      await container.read(recentFilesControllerProvider.future);
      return container.read(recentFilesControllerProvider.notifier);
    }

    test('aynı belge tekrar seçilince tek kayıt kalır ve eski kopya silinir', () async {
      final container = mobileContainer();
      final controller = await ready(container);
      final first = pick(uuid1, 'rapor.pdf', '%PDF-aynı içerik');
      final other = pick(uuid2, 'rapor.pdf', '%PDF-başka, daha uzun içerik');
      final again = pick(uuid3, 'rapor.pdf', '%PDF-aynı içerik');

      await controller.recordOpened(path: first, name: 'rapor.pdf');
      await controller.recordOpened(path: other, name: 'rapor.pdf');
      await controller.recordOpened(path: again, name: 'rapor.pdf');

      final list = container.read(recentFilesControllerProvider).value!;
      expect(list.map((f) => f.path), [again, other], reason: 'boyutu farklı olan ayrı belge sayılır');
      expect(list.first.fileSize, File(again).lengthSync());
      expect(File(first).existsSync(), isFalse, reason: 'yerini alan kopya diskte kalmamalı');
      expect(Directory(p.dirname(first)).existsSync(), isFalse);
      expect(File(other).existsSync(), isTrue);
      expect(File(again).existsSync(), isTrue);
    });

    test('kayıt kaldırılınca kopyası silinir; liste temizlenince önbellek de temizlenir', () async {
      final container = mobileContainer();
      final controller = await ready(container);
      final a = pick(uuid1, 'a.pdf', '%PDF-a');
      final b = pick(uuid2, 'b.pdf', '%PDF-b');
      await controller.recordOpened(path: a, name: 'a.pdf');
      await controller.recordOpened(path: b, name: 'b.pdf');

      await controller.remove(a);
      expect(File(a).existsSync(), isFalse);
      expect(File(b).existsSync(), isTrue);

      await controller.clear();
      expect(container.read(recentFilesControllerProvider).value, isEmpty);
      expect(copies.clearAllCalls, 1);
    });

    test('masaüstünde liste temizlenirken dosyalara dokunulmaz', () async {
      final container = ProviderContainer.test(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          pickerCopiesProvider.overrideWithValue(const PickerCopies(enabled: false)),
        ],
      );
      final controller = await ready(container);
      final a = pick(uuid1, 'a.pdf', '%PDF-a');
      final again = pick(uuid2, 'a.pdf', '%PDF-a');
      await controller.recordOpened(path: a, name: 'a.pdf');
      await controller.recordOpened(path: again, name: 'a.pdf');
      expect(container.read(recentFilesControllerProvider).value, hasLength(2));

      await controller.clear();
      expect(File(a).existsSync(), isTrue);
      expect(File(again).existsSync(), isTrue);
    });
  });
}
