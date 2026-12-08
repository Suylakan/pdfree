import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdfree/core/files/file_picker_service.dart';

void main() {
  const uuid = '3f2504e0-4f89-41d3-9a0c-0305e82c3301';

  group('isPickerCachePath', () {
    test('Android ve iOS seçici kopyaları tanınır', () {
      expect(isPickerCachePath('/data/user/0/app.pdfree/cache/file_picker/$uuid/rapor.pdf'), isTrue);
      expect(
        isPickerCachePath('/private/var/mobile/Containers/Data/Application/X/tmp/flutter_file_picker/${uuid.toUpperCase()}/rapor.pdf'),
        isTrue,
      );
    });

    test('kullanıcı klasörleri ve UUID olmayan alt klasörler tanınmaz', () {
      expect(isPickerCachePath('/home/ayse/Belgeler/rapor.pdf'), isFalse);
      expect(isPickerCachePath('/data/user/0/app/cache/file_picker/rapor.pdf'), isFalse);
      expect(isPickerCachePath('/data/user/0/app/cache/file_picker/eski/rapor.pdf'), isFalse);
      expect(isPickerCachePath('/home/ayse/file_picker_yedek/$uuid/rapor.pdf'), isFalse);
    });
  });

  group('PickerCopies', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('pdfree_picker_'));
    tearDown(() => dir.deleteSync(recursive: true));

    File makeCopy(String name) {
      final copy = File(p.join(dir.path, 'file_picker', uuid, name));
      copy.parent.createSync(recursive: true);
      copy.writeAsStringSync('%PDF-1.7');
      return copy;
    }

    test('masaüstünde (enabled: false) hiçbir yol kopya sayılmaz ve silinmez', () async {
      final copy = makeCopy('rapor.pdf');
      const copies = PickerCopies(enabled: false);
      expect(copies.isCopy(copy.path), isFalse);
      await copies.delete(copy.path);
      expect(copy.existsSync(), isTrue);
      await copies.clearAll(); // masaüstünde eklentiye hiç gitmez
    });

    test('mobilde kopya ve UUID klasörü silinir', () async {
      final copy = makeCopy('rapor.pdf');
      const copies = PickerCopies(enabled: true);
      expect(copies.isCopy(copy.path), isTrue);
      await copies.delete(copy.path);
      expect(copy.existsSync(), isFalse);
      expect(copy.parent.existsSync(), isFalse);
      expect(Directory(p.join(dir.path, 'file_picker')).existsSync(), isTrue);
    });

    test('seçici kopyası olmayan dosyaya dokunulmaz', () async {
      final own = File(p.join(dir.path, 'rapor.pdf'))..writeAsStringSync('x');
      await const PickerCopies(enabled: true).delete(own.path);
      expect(own.existsSync(), isTrue);
    });
  });
}
