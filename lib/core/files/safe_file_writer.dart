import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import '../utils/file_names.dart';

/// Dosyaları yarım kalma riskine karşı güvenli yazar.
///
/// 1. İçerik önce hedefle AYNI klasörde geçici bir dosyaya yazılır.
/// 2. Yazma tamamen başarılı olursa geçici dosya hedefin yerine taşınır
///    (aynı disk içinde taşıma atomiktir: ya eski dosya kalır ya yenisi).
/// Böylece elektrik kesilse ya da hata olsa bile orijinal dosya bozulmaz.
abstract final class SafeFileWriter {
  /// [write] ile içeriği geçici dosyaya yazar ve geçici dosyanın yolunu döndürür.
  /// Hata olursa geçici dosya silinir.
  static Future<String> writeTemp({
    required String nearPath,
    required Future<void> Function(RandomAccessFile sink) write,
  }) async {
    final temp = await _createTempFile(nearPath);
    RandomAccessFile? sink;
    try {
      sink = await temp.open(mode: FileMode.writeOnly);
      await write(sink);
      await sink.flush();
      await sink.close();
      sink = null;
      return temp.path;
    } catch (_) {
      await sink?.close();
      await _tryDelete(temp);
      await _removePrivateDir(temp.path);
      rethrow;
    }
  }

  /// Hedefin yanında (yazılamıyorsa özel geçici klasörde) BOŞ bir geçici dosya
  /// oluşturur ve yolunu döndürür. İçeriği başka bir işlem (ör. arka plan isolate'i)
  /// yazar; sonra [commit] ya da [discard] çağrılmalıdır.
  static Future<String> reserveTemp({required String nearPath}) async => (await _createTempFile(nearPath)).path;

  /// Geçici dosyayı [destination] yerine taşır (varsa üzerine yazar).
  ///
  /// [destination] sembolik bağlantıysa bağlantının kendisi değil, gösterdiği
  /// gerçek dosya güncellenir. POSIX'te (Linux/macOS) orijinal dosyanın izin
  /// bitleri (ör. 0600) yeni dosyaya aktarılır; Windows'ta davranış aynıdır.
  static Future<void> commit(String tempPath, String destination) async {
    final temp = File(tempPath);
    final target = await _resolveLink(destination);
    await _copyPermissions(from: target, to: tempPath);
    try {
      await temp.rename(target);
    } on FileSystemException {
      // Farklı disk/birim ise (ya da macOS sanal alanı klasöre yazdırmıyorsa)
      // taşıma yapılamaz: kopyala, sonra sil.
      await temp.copy(target);
      await _tryDelete(temp);
    }
    await _removePrivateDir(tempPath);
  }

  static Future<void> discard(String tempPath) async {
    await _tryDelete(File(tempPath));
    await _removePrivateDir(tempPath);
  }

  /// Hedef klasöre yazılamadığında kullanılan özel geçici klasörlerin ön eki.
  static const _privatePrefix = 'pdfree-tmp-';

  static Future<File> _createTempFile(String nearPath) async {
    // Bağlantının değil gerçek dosyanın klasörü: taşıma aynı diskte (atomik) kalsın.
    final near = await _resolveLink(nearPath);
    // Ad kısa tutulur: uzun belge adlarında da 255 bayt sınırı aşılmaz.
    final base = truncateUtf8(p.basenameWithoutExtension(near), 40);
    final name = '.$base.pdfree-${DateTime.now().microsecondsSinceEpoch}.tmp';
    final sameDir = File(p.join(p.dirname(near), name));
    try {
      return await sameDir.create(exclusive: true);
    } on FileSystemException {
      // Hedef klasöre yazılamıyorsa (ör. salt okunur) sistem geçici klasörünü kullan;
      // ama YALNIZCA bu kullanıcıya açık özel bir alt klasörde (POSIX'te mkdtemp → 0700).
      // Linux'ta /tmp herkese açıktır; şifresi çözülmüş içerik orada beklememeli.
      final private = await Directory.systemTemp.createTemp(_privatePrefix);
      try {
        return await File(p.join(private.path, name)).create(exclusive: true);
      } catch (_) {
        await _removePrivateDir(p.join(private.path, name));
        rethrow;
      }
    }
  }

  /// Geçici dosya [_createTempFile]'ın özel klasöründeyse, boşalan klasörü de siler.
  static Future<void> _removePrivateDir(String tempPath) async {
    final dir = Directory(p.dirname(tempPath));
    if (!p.basename(dir.path).startsWith(_privatePrefix)) return;
    if (!p.equals(p.dirname(dir.path), Directory.systemTemp.path)) return;
    try {
      await dir.delete(); // özyinelemesiz: içinde başka dosya varsa dokunulmaz
    } on FileSystemException {
      // Silinemezse sorun değil; klasör yalnızca bu kullanıcıya açıktır.
    }
  }

  /// [path] sembolik bağlantıysa gösterdiği gerçek yolu, değilse [path]'i döndürür.
  static Future<String> _resolveLink(String path) async {
    try {
      if (await FileSystemEntity.isLink(path)) return await File(path).resolveSymbolicLinks();
    } on FileSystemException {
      // Kırık bağlantı vb.: verilen yol olduğu gibi kullanılır.
    }
    return path;
  }

  /// [from] varsa izin bitlerini (rwx, 0o777) [to] dosyasına uygular. Yalnızca POSIX.
  ///
  /// Geçici dosya umask varsayılanıyla (genelde 0644) oluşur; taşınınca orijinalin
  /// yerini alacağı için izinleri ÖNCEDEN orijinalinkiyle aynı yapılır. Hata olursa
  /// kaydetme engellenmez (ör. izin desteklemeyen FAT/SMB diskleri).
  static Future<void> _copyPermissions({required String from, required String to}) async {
    if (Platform.isWindows) return;
    final stat = await FileStat.stat(from);
    if (stat.type != FileSystemEntityType.file) return; // yeni dosya: varsayılan izinler
    _PosixChmod.apply(to, stat.mode & 0x1FF); // 0x1FF = 0o777
  }

  static Future<void> _tryDelete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Silinemezse sorun değil; geçici dosya gizli adlıdır.
    }
  }
}

typedef _ChmodNative16 = ffi.Int32 Function(ffi.Pointer<Utf8> path, ffi.Uint16 mode);
typedef _ChmodNative32 = ffi.Int32 Function(ffi.Pointer<Utf8> path, ffi.Uint32 mode);
typedef _ChmodDart = int Function(ffi.Pointer<Utf8> path, int mode);

/// libc `chmod` çağrısı (dart:io'da dosya izni değiştirme yok).
///
/// Uygulamanın kendi geçici dosyasına uygulandığı için macOS sanal alanında da çalışır.
abstract final class _PosixChmod {
  static final _ChmodDart? _chmod = _lookup();

  static _ChmodDart? _lookup() {
    if (Platform.isWindows) return null;
    try {
      final libc = ffi.DynamicLibrary.process();
      // mode_t: Apple platformlarında 16 bit, Linux/Android'de 32 bit.
      return Platform.isMacOS || Platform.isIOS
          ? libc.lookupFunction<_ChmodNative16, _ChmodDart>('chmod')
          : libc.lookupFunction<_ChmodNative32, _ChmodDart>('chmod');
    } catch (_) {
      return null;
    }
  }

  /// Başarılıysa `true`. İşlev bulunamaz ya da çağrı başarısız olursa `false`.
  static bool apply(String path, int mode) {
    final chmod = _chmod;
    if (chmod == null) return false;
    final nativePath = path.toNativeUtf8();
    try {
      return chmod(nativePath, mode) == 0;
    } finally {
      malloc.free(nativePath);
    }
  }
}
