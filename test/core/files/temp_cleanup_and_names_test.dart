import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/files/safe_file_writer.dart';
import 'package:pdfree/core/files/temp_cleanup.dart';
import 'package:pdfree/core/utils/file_names.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('cleanup_root_'));
  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('yarıda kalan geçici klasörler', () {
    test('eski pdfree klasörleri silinir; yeniler, adsız belge ve başka klasörler kalır', () async {
      Directory make(String name) => Directory('${root.path}/$name')..createSync();
      final oldWork = make('pdfree-work-aaa');
      File('${oldWork.path}/raw.pdf').writeAsStringSync('çözülmüş içerik');
      final oldExport = make('pdfree-bbb');
      final freshWork = make('pdfree-work-ccc');
      final untitled = make('pdfree-new-ddd');
      final other = make('baska-uygulama');

      // Klasörler "3 saat sonra" bakılıyormuş gibi; adsız belge 24 saati doldurmadı.
      final later = DateTime.now().add(const Duration(hours: 3));
      final removed = await cleanStaleTempDirs(root: root, now: later, olderThan: const Duration(hours: 2));
      expect(removed, 3); // oldWork, oldExport, freshWork (hepsi 3 saatlik)
      expect(oldWork.existsSync(), isFalse);
      expect(oldExport.existsSync(), isFalse);
      expect(freshWork.existsSync(), isFalse);
      expect(untitled.existsSync(), isTrue, reason: 'adsız belge 24 saat beklenir');
      expect(other.existsSync(), isTrue, reason: 'başka uygulamanın klasörüne dokunulmaz');

      final now = DateTime.now();
      make('pdfree-tmp-eee');
      expect(await cleanStaleTempDirs(root: root, now: now), 0, reason: 'yeni klasör silinmez');
    });
  });

  group('uzun dosya adları', () {
    test('ön ad 150 bayta kısalır, karakter bölünmez', () {
      final longName = '${'ş' * 200}.pdf';
      final base = exportBaseName(longName);
      expect(utf8.encode(base).length, lessThanOrEqualTo(kMaxBaseNameBytes));
      expect(base, 'ş' * 75);
      expect(exportBaseName('Rapor.pdf'), 'Rapor');
      expect(exportBaseName('...pdf'), 'belge');
    });

    test('çok uzun adlı belgenin yanında geçici dosya oluşturulabilir', () async {
      final name = '${'a' * 240}.pdf'; // 244 bayt: işletim sisteminin kabul ettiği bir ad
      final temp = await SafeFileWriter.reserveTemp(nearPath: '${root.path}/$name');
      expect(File(temp).existsSync(), isTrue);
      expect(utf8.encode(temp.split(Platform.pathSeparator).last).length, lessThan(100));
      await SafeFileWriter.discard(temp);
    });
  });
}
