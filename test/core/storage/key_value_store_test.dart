import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdfree/core/storage/key_value_store.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('pdfree_kv_'));
  tearDown(() => dir.deleteSync(recursive: true));

  LocalFileKeyValueStore store({KeyValueStore? legacy}) =>
      LocalFileKeyValueStore(() async => dir, legacy: legacy);

  File file() => File(p.join(dir.path, LocalFileKeyValueStore.fileName));

  group('LocalFileKeyValueStore', () {
    test('yazılanlar dosyada kalır, yeni örnek okur; silme kalıcıdır', () async {
      final first = store();
      await first.setString('a', '1');
      await first.setString('b', 'iki');
      expect(await first.getString('a'), '1');

      final second = store();
      expect(await second.getString('b'), 'iki');
      await second.remove('a');
      expect(await store().getString('a'), isNull);
      expect(await store().getString('b'), 'iki');
      expect(dir.listSync().map((e) => p.basename(e.path)), [LocalFileKeyValueStore.fileName],
          reason: 'geçici dosya kalmaz');
    });

    test('arka arkaya yazmalar sırayla kaydedilir', () async {
      final s = store();
      await Future.wait([for (var i = 0; i < 20; i++) s.setString('k$i', '$i')]);
      final reread = store();
      for (var i = 0; i < 20; i++) {
        expect(await reread.getString('k$i'), '$i');
      }
    });

    test('eski depodaki (Roaming) kayıt bir kez taşınır ve oradan silinir', () async {
      final legacy = InMemoryKeyValueStore({'son': '[1]', 'tema': 'dark'});
      final s = store(legacy: legacy);

      expect(await s.getString('son'), '[1]');
      expect(await legacy.getString('son'), isNull, reason: 'eski kopya silinir');
      expect(await store().getString('son'), '[1]', reason: 'yerel dosyaya yazıldı');

      // Yerelde değer varsa eski depoya hiç bakılmaz, üzerine yazılmaz.
      await legacy.setString('son', 'eski');
      expect(await s.getString('son'), '[1]');

      // Silme eski konumdaki kopyayı da siler.
      await s.remove('tema');
      expect(await legacy.getString('tema'), isNull);
      expect(await s.getString('tema'), isNull);
    });

    test('bozuk dosya: boş başlanır, sonraki yazma dosyayı düzeltir', () async {
      file().writeAsStringSync('{bozuk');
      final s = store();
      expect(await s.getString('a'), isNull);
      await s.setString('a', '1');
      expect(await store().getString('a'), '1');
    });
  });
}
