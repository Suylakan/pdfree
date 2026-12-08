import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdfree/core/files/safe_file_writer.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('pdfree_safe_'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<String> writeTemp(String nearPath, String content) => SafeFileWriter.writeTemp(
    nearPath: nearPath,
    write: (sink) => sink.writeFrom(utf8.encode(content)),
  );

  /// Klasörde kalan geçici dosyalar (gizli `.pdfree-*.tmp`).
  List<String> leftovers() =>
      dir.listSync().map((e) => p.basename(e.path)).where((n) => n.contains('.pdfree-')).toList();

  test('commit var olan dosyanın yerine geçer, geçici dosya kalmaz', () async {
    final dest = File(p.join(dir.path, 'belge.pdf'))..writeAsStringSync('eski');
    final temp = await writeTemp(dest.path, 'yeni');
    expect(p.dirname(temp), dir.path, reason: 'geçici dosya hedefle aynı klasörde olmalı');

    await SafeFileWriter.commit(temp, dest.path);

    expect(dest.readAsStringSync(), 'yeni');
    expect(File(temp).existsSync(), isFalse);
    expect(leftovers(), isEmpty);
  });

  test('commit olmayan hedefi oluşturur', () async {
    final dest = p.join(dir.path, 'yeni.pdf');
    final temp = await writeTemp(dest, 'içerik');
    await SafeFileWriter.commit(temp, dest);
    expect(File(dest).readAsStringSync(), 'içerik');
  });

  test('yazma hata verirse geçici dosya silinir', () async {
    final dest = p.join(dir.path, 'belge.pdf');
    await expectLater(
      SafeFileWriter.writeTemp(nearPath: dest, write: (_) async => throw const FileSystemException('deneme')),
      throwsA(isA<FileSystemException>()),
    );
    expect(leftovers(), isEmpty);
  });

  test('discard geçici dosyayı siler', () async {
    final temp = await writeTemp(p.join(dir.path, 'belge.pdf'), 'x');
    await SafeFileWriter.discard(temp);
    expect(File(temp).existsSync(), isFalse);
  });

  test('sembolik bağlantı korunur, gösterdiği gerçek dosya güncellenir', () async {
    final realDir = Directory(p.join(dir.path, 'gercek'))..createSync();
    final real = File(p.join(realDir.path, 'belge.pdf'))..writeAsStringSync('eski');
    final link = Link(p.join(dir.path, 'kisayol.pdf'));
    try {
      link.createSync(real.path);
    } on FileSystemException catch (e) {
      // Windows'ta sembolik bağlantı için Geliştirici Modu / yönetici yetkisi gerekir.
      markTestSkipped('Sembolik bağlantı oluşturulamadı: ${e.message}');
      return;
    }

    final temp = await writeTemp(link.path, 'yeni');
    expect(p.equals(p.dirname(temp), realDir.resolveSymbolicLinksSync()), isTrue,
        reason: 'geçici dosya gerçek dosyanın klasöründe olmalı (atomik taşıma)');
    await SafeFileWriter.commit(temp, link.path);

    expect(FileSystemEntity.isLinkSync(link.path), isTrue, reason: 'bağlantı düz dosyaya dönüşmemeli');
    expect(real.readAsStringSync(), 'yeni');
    expect(File(link.path).readAsStringSync(), 'yeni');
    expect(realDir.listSync().map((e) => p.basename(e.path)), ['belge.pdf']);
  });

  test('hedef klasöre yazılamazsa geçici dosya özel bir klasörde hazırlanır; iş bitince klasör silinir', () async {
    // Olmayan klasör: geçici dosya hedefin yanında oluşturulamaz.
    final unwritable = p.join(dir.path, 'yok', 'belge.pdf');
    final dest = p.join(dir.path, 'belge.pdf');

    Future<String> fallbackTemp(String content) async {
      final temp = await writeTemp(unwritable, content);
      final private = p.dirname(temp);
      expect(p.equals(p.dirname(private), Directory.systemTemp.path), isTrue);
      expect(p.basename(private), startsWith('pdfree-tmp-'), reason: 'paylaşılan /tmp klasörüne doğrudan yazılmaz');
      return temp;
    }

    final committed = await fallbackTemp('yeni');
    await SafeFileWriter.commit(committed, dest);
    expect(File(dest).readAsStringSync(), 'yeni');
    expect(Directory(p.dirname(committed)).existsSync(), isFalse);

    final discarded = await fallbackTemp('atılacak');
    await SafeFileWriter.discard(discarded);
    expect(Directory(p.dirname(discarded)).existsSync(), isFalse);
  });

  test(
    'POSIX: orijinal dosyanın izinleri (0600, 0640) korunur',
    () async {
      for (final mode in const ['600', '640']) {
        final dest = File(p.join(dir.path, 'ozel-$mode.pdf'))..writeAsStringSync('eski');
        final chmod = await Process.run('chmod', [mode, dest.path]);
        expect(chmod.exitCode, 0, reason: '${chmod.stderr}');

        final temp = await writeTemp(dest.path, 'yeni');
        await SafeFileWriter.commit(temp, dest.path);

        expect(dest.readAsStringSync(), 'yeni');
        expect(dest.statSync().mode & 0x1FF, int.parse(mode, radix: 8));
      }
    },
    skip: Platform.isWindows ? 'Windows dosya izinleri POSIX modu kullanmaz' : false,
  );
}
