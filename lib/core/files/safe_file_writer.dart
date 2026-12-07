import 'dart:io';

import 'package:path/path.dart' as p;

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
      rethrow;
    }
  }

  /// Geçici dosyayı [destination] yerine taşır (varsa üzerine yazar).
  static Future<void> commit(String tempPath, String destination) async {
    final temp = File(tempPath);
    try {
      await temp.rename(destination);
    } on FileSystemException {
      // Farklı disk/birim ise taşıma yapılamaz: kopyala, sonra sil.
      await temp.copy(destination);
      await _tryDelete(temp);
    }
  }

  static Future<void> discard(String tempPath) => _tryDelete(File(tempPath));

  static Future<File> _createTempFile(String nearPath) async {
    final name = '.${p.basenameWithoutExtension(nearPath)}.pdfree-${DateTime.now().microsecondsSinceEpoch}.tmp';
    final sameDir = File(p.join(p.dirname(nearPath), name));
    try {
      return await sameDir.create(exclusive: true);
    } on FileSystemException {
      // Hedef klasöre yazılamıyorsa (ör. salt okunur) sistem geçici klasörünü kullan.
      return File(p.join(Directory.systemTemp.path, name)).create(exclusive: true);
    }
  }

  static Future<void> _tryDelete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Silinemezse sorun değil; geçici dosya gizli adlıdır.
    }
  }
}
