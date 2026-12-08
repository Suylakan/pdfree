import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/storage/key_value_store.dart';
import 'package:pdfree/features/home/data/recent_files_repository.dart';
import 'package:pdfree/features/home/domain/recent_file.dart';

RecentFile _file(String path, {int minute = 0}) =>
    RecentFile(path: path, name: path.split('/').last, openedAt: DateTime(2026, 12, 7, 10, minute), pageCount: 3);

void main() {
  group('RecentFilesRepository', () {
    test('kaydedilen liste aynen geri okunur', () async {
      final store = InMemoryKeyValueStore();
      final repo = RecentFilesRepository(store);
      final files = [_file('/a/1.pdf', minute: 2), _file('/a/2.pdf', minute: 1)];
      await repo.save(files);
      expect(await repo.load(), files);
    });

    test('boş depo → boş liste', () async {
      expect(await RecentFilesRepository(InMemoryKeyValueStore()).load(), isEmpty);
    });

    test('bozuk JSON uygulamayı çökertmez, boş liste döner', () async {
      final store = InMemoryKeyValueStore({RecentFilesRepository.storageKey: '{bozuk'});
      expect(await RecentFilesRepository(store).load(), isEmpty);
    });

    test('geçersiz kayıtlar atlanır, geçerliler okunur', () async {
      final store = InMemoryKeyValueStore({
        RecentFilesRepository.storageKey:
            '[{"path":"/x.pdf","name":"x.pdf","openedAt":"2026-12-07T10:00:00Z"},{"path":42},"metin"]',
      });
      final list = await RecentFilesRepository(store).load();
      expect(list.single.path, '/x.pdf');
      expect(list.single.pageCount, isNull);
    });

    test('yeni açılan dosya başa eklenir, aynı yol tekrarlanmaz', () {
      final repo = RecentFilesRepository(InMemoryKeyValueStore());
      var list = <RecentFile>[];
      list = repo.withOpened(list, _file('/a/1.pdf'));
      list = repo.withOpened(list, _file('/a/2.pdf'));
      list = repo.withOpened(list, _file('/a/1.pdf', minute: 5));
      expect(list.map((f) => f.path), ['/a/1.pdf', '/a/2.pdf']);
      expect(list.first.openedAt.minute, 5);
    });

    test('en fazla maxEntries kayıt tutulur', () {
      final repo = RecentFilesRepository(InMemoryKeyValueStore(), maxEntries: 3);
      var list = <RecentFile>[];
      for (var i = 0; i < 5; i++) {
        list = repo.withOpened(list, _file('/a/$i.pdf'));
      }
      expect(list.map((f) => f.path), ['/a/4.pdf', '/a/3.pdf', '/a/2.pdf']);
    });

    test('Windows tarzı yollarda büyük/küçük harf farkı aynı dosya sayılır', () {
      final repo = RecentFilesRepository(InMemoryKeyValueStore(), caseInsensitivePaths: true);
      var list = repo.withOpened(const [], _file('C:/Belgeler/Rapor.pdf'));
      list = repo.withOpened(list, _file('c:/belgeler/RAPOR.pdf'));
      expect(list, hasLength(1));
      expect(repo.without(list, 'C:/BELGELER/rapor.pdf'), isEmpty);
    });

    test('dosya boyutu (size) kaydedilir ve geri okunur; eski kayıtlarda yoktur', () async {
      final store = InMemoryKeyValueStore();
      final repo = RecentFilesRepository(store);
      final withSize = RecentFile(path: '/c/1/a.pdf', name: 'a.pdf', openedAt: DateTime(2026, 12, 7), fileSize: 2048);
      await repo.save([withSize, _file('/a/2.pdf')]);
      final loaded = await repo.load();
      expect(loaded, [withSize, _file('/a/2.pdf')]);
      expect(loaded.last.fileSize, isNull);
    });
  });

  group('mobil seçici kopyaları', () {
    // Seçici her seçimde aynı belgeyi yeni bir önbellek yoluna kopyalar.
    bool isCopy(String path) => path.startsWith('/cache/file_picker/');
    RecentFile copy(String uuid, String name, int? size, {int minute = 0}) => RecentFile(
      path: '/cache/file_picker/$uuid/$name',
      name: name,
      openedAt: DateTime(2026, 12, 7, 10, minute),
      fileSize: size,
    );

    test('aynı ad + boyuttaki kopyalar tek kayıt olur (en yenisi kalır)', () {
      final repo = RecentFilesRepository(InMemoryKeyValueStore(), isTemporaryCopy: isCopy);
      var list = repo.withOpened(const [], copy('u1', 'rapor.pdf', 1000));
      list = repo.withOpened(list, copy('u2', 'diger.pdf', 1000, minute: 1));
      list = repo.withOpened(list, copy('u3', 'rapor.pdf', 1000, minute: 2));
      expect(list.map((f) => f.path), ['/cache/file_picker/u3/rapor.pdf', '/cache/file_picker/u2/diger.pdf']);
    });

    test('ad aynı ama boyut farklı (ya da bilinmiyor) ise ayrı belge sayılır', () {
      final repo = RecentFilesRepository(InMemoryKeyValueStore(), isTemporaryCopy: isCopy);
      var list = repo.withOpened(const [], copy('u1', 'rapor.pdf', 1000));
      list = repo.withOpened(list, copy('u2', 'rapor.pdf', 2000));
      list = repo.withOpened(list, copy('u3', 'rapor.pdf', null));
      expect(list, hasLength(3));
    });

    test('masaüstünde (kopya değil) aynı ad + boyut farklı yollarda ayrı kalır', () {
      final repo = RecentFilesRepository(InMemoryKeyValueStore());
      var list = repo.withOpened(const [], copy('u1', 'rapor.pdf', 1000));
      list = repo.withOpened(list, copy('u2', 'rapor.pdf', 1000));
      expect(list, hasLength(2));
    });
  });
}
