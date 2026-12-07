import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/storage/key_value_store.dart';
import 'package:pdfree/features/home/application/recent_files_controller.dart';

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
}
