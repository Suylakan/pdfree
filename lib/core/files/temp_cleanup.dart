import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

/// Android'de kamera uygulaması açıkken sistem PDFree'yi kapattıysa, dönen çekim
/// "kayıp veri" olarak bekler: belge fotoğrafı önbellekte kalmasın diye silinir.
Future<void> discardLostCameraCaptures() async {
  if (kIsWeb || !Platform.isAndroid) return;
  try {
    final lost = await ImagePicker().retrieveLostData();
    for (final file in lost.files ?? const <XFile>[]) {
      try {
        await File(file.path).delete();
      } on FileSystemException {
        // Zaten yok.
      }
    }
  } catch (_) {
    // Eklenti yoksa ya da hata: temizlik isteğe bağlı.
  }
}

/// Uygulama kapanmadan (çökme, sistemin uygulamayı öldürmesi) yarıda kalan işlerin
/// geçici klasörlerini siler. Bunlarda şifresi çözülmüş PDF kopyaları ve sayfa resimleri
/// bulunabilir; cihazda gereksiz yer de kaplarlar.
///
/// Yalnızca uygulamanın kendi `pdfree-*` klasörlerine dokunulur ve yalnızca
/// [olderThan]'dan eski olanlar silinir (aynı anda çalışan başka bir pencerenin
/// süren işi bozulmasın). Adsız (taranan / resimlerden) belgelerin klasörleri daha
/// uzun bekletilir: açık bir pencerede hâlâ kullanılıyor olabilirler.
Future<int> cleanStaleTempDirs({
  Duration olderThan = const Duration(hours: 2),
  Duration untitledOlderThan = const Duration(hours: 24),
  Directory? root,
  DateTime? now,
}) async {
  final base = root ?? Directory.systemTemp;
  final current = now ?? DateTime.now();
  var removed = 0;
  try {
    await for (final entity in base.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final name = p.basename(entity.path);
      if (!name.startsWith('pdfree')) continue;
      final limit = name.startsWith('pdfree-new-') ? untitledOlderThan : olderThan;
      try {
        final modified = (await entity.stat()).modified;
        if (current.difference(modified) < limit) continue;
        await entity.delete(recursive: true);
        removed++;
      } on FileSystemException {
        // Kullanımda (Windows'ta açık dosya) ya da yetki yok: dokunma.
      }
    }
  } on FileSystemException {
    // Geçici klasör okunamıyor: temizlik isteğe bağlı.
  }
  return removed;
}
