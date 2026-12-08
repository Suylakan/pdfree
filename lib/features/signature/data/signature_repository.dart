import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../domain/saved_signature.dart';

/// Kayıtlı imzaları uygulamanın özel klasöründe bir JSON dosyasında tutar.
///
/// Yalnızca cihazda kalır; Android'de otomatik bulut yedeği kapalıdır, Windows'ta
/// dolaşan (Roaming) profil yerine yerel (Local) AppData kullanılır.
class SignatureRepository {
  SignatureRepository(this._directory, {this.legacyDirectory});

  static const fileName = 'signatures.v1.json';
  static const maxSignatures = 10;

  final Future<Directory> Function() _directory;

  /// Verilirse oradaki eski imza dosyası ilk erişimde yeni klasöre taşınır ve
  /// eski kopya silinir (ör. Windows'ta Roaming AppData).
  final Future<Directory> Function()? legacyDirectory;

  /// Eski konumdan taşıma yalnızca bir kez yapılır.
  Future<void>? _migration;

  Future<File> _file() async {
    await (_migration ??= _migrateLegacy());
    return File(p.join((await _directory()).path, fileName));
  }

  Future<List<SavedSignature>> load() async {
    final file = await _file();
    if (!await file.exists()) return const [];
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return const [];
      return decoded.map(SavedSignature.tryFromJson).whereType<SavedSignature>().toList(growable: false);
    } on FormatException {
      return const [];
    }
  }

  Future<void> save(List<SavedSignature> signatures) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    // Önce geçici dosyaya yaz, sonra taşı: yarım yazılmış dosya oluşmaz.
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode([for (final s in signatures) s.toJson()]), flush: true);
    await temp.rename(file.path);
  }

  /// Eski konumdaki imza dosyasını (ör. Windows Roaming AppData) yeni klasöre taşır.
  ///
  /// Önce geçici adla kopyalanıp yeniden adlandırılır: yarıda kesilirse eski dosya
  /// yerinde kalır, imzalar kaybolmaz. Yeni konumda zaten dosya varsa o korunur.
  Future<void> _migrateLegacy() async {
    final legacy = legacyDirectory;
    if (legacy == null) return;
    try {
      final from = File(p.join((await legacy()).path, fileName));
      if (!await from.exists()) return;
      final to = File(p.join((await _directory()).path, fileName));
      if (p.equals(from.path, to.path)) return;
      if (!await to.exists()) {
        await to.parent.create(recursive: true);
        final temp = await from.copy('${to.path}.tmp');
        await temp.rename(to.path);
      }
      await from.delete();
    } on Exception {
      // Taşınamazsa eski dosya yerinde kalır; bir sonraki açılışta yeniden denenir.
    }
  }
}

final signatureRepositoryProvider = Provider<SignatureRepository>((ref) {
  if (!kIsWeb && Platform.isWindows) {
    // Roaming AppData, etki alanındaki dolaşan profillerle sunucuya eşitlenir; imzalar
    // cihazda kalsın diye Local AppData kullanılır. path_provider_windows'ta "cache"
    // klasörü %LOCALAPPDATA%\<şirket>\<ürün> klasörüdür (sistem bunu kendiliğinden silmez).
    // Önceki sürümlerin Roaming'e yazdığı dosya ilk açılışta buraya taşınır.
    return SignatureRepository(getApplicationCacheDirectory, legacyDirectory: getApplicationSupportDirectory);
  }
  // TODO(ios): iOS'ta Application Support iCloud/iTunes yedeğine dahildir; imzalar bu
  // yolla cihaz dışına çıkabilir. Dosyaya (ya da klasörüne) NSURLIsExcludedFromBackupKey
  // verilmeli (küçük bir platform kanalı gerekir). Son açılanlar listesi de
  // NSUserDefaults üzerinden yedeklenir.
  return SignatureRepository(getApplicationSupportDirectory);
});
