import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Küçük kalıcı veriler için soyut depo (ayarlar, son dosyalar).
///
/// İş mantığı bu arayüze bağlıdır; testlerde [InMemoryKeyValueStore] kullanılır.
abstract interface class KeyValueStore {
  Future<String?> getString(String key);
  Future<void> setString(String key, String value);
  Future<void> remove(String key);
}

/// Gerçek uygulamadaki depo (Windows dışı): SharedPreferencesAsync (yalnızca cihazda saklanır).
class SharedPreferencesStore implements KeyValueStore {
  SharedPreferencesStore([SharedPreferencesAsync? prefs]) : _prefs = prefs ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;

  @override
  Future<String?> getString(String key) => _prefs.getString(key);

  @override
  Future<void> setString(String key, String value) => _prefs.setString(key, value);

  @override
  Future<void> remove(String key) => _prefs.remove(key);
}

/// Testler için bellek içi depo.
class InMemoryKeyValueStore implements KeyValueStore {
  InMemoryKeyValueStore([Map<String, String>? initial]) : _data = {...?initial};

  final Map<String, String> _data;

  @override
  Future<String?> getString(String key) async => _data[key];

  @override
  Future<void> setString(String key, String value) async => _data[key] = value;

  @override
  Future<void> remove(String key) async => _data.remove(key);
}

/// Küçük verileri bir klasördeki tek JSON dosyasında tutan depo.
///
/// Windows'ta kullanılır: shared_preferences_windows dosyasını dolaşan (Roaming)
/// AppData'ya yazar; etki alanındaki dolaşan profillerde o klasör sunucuya eşitlenir
/// ve son açılan dosya adları cihazdan çıkar. Bu depo yerel (Local) AppData'yı kullanır.
class LocalFileKeyValueStore implements KeyValueStore {
  LocalFileKeyValueStore(this._directory, {this.legacy});

  static const fileName = 'preferences.v1.json';

  final Future<Directory> Function() _directory;

  /// Verilirse yerel dosyada olmayan bir anahtar buradan okunur, yerel dosyaya
  /// taşınır ve buradan silinir (önceki sürümlerin Roaming'deki kayıtları).
  final KeyValueStore? legacy;

  Future<Map<String, String>>? _data;

  /// Dosya yazımları sırayla yapılır (aynı anda iki yazma birbirini bozmasın).
  Future<void> _writes = Future.value();

  @override
  Future<String?> getString(String key) async {
    final data = await _load();
    final value = data[key];
    if (value != null) return value;
    final old = await _legacyGet(key);
    if (old == null) return null;
    // Bu arada yeni bir değer yazıldıysa o geçerlidir.
    final migrated = data.putIfAbsent(key, () => old);
    try {
      await _persist(data);
      await _legacyRemove(key); // ancak yerel kopya yazıldıktan SONRA
    } on Exception {
      // Yazılamazsa eski kayıt yerinde kalır; sonraki açılışta yeniden denenir.
    }
    return migrated;
  }

  @override
  Future<void> setString(String key, String value) async {
    final data = await _load();
    data[key] = value;
    await _persist(data);
  }

  @override
  Future<void> remove(String key) async {
    final data = await _load();
    data.remove(key);
    await _persist(data);
    await _legacyRemove(key); // eski konumda da kalmasın
  }

  Future<File> _file() async => File(p.join((await _directory()).path, fileName));

  Future<Map<String, String>> _load() => _data ??= _read();

  Future<Map<String, String>> _read() async {
    try {
      final file = await _file();
      if (!await file.exists()) return {};
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return {};
      return {
        for (final MapEntry(:key, :value) in decoded.entries)
          if (key is String && value is String) key: value,
      };
    } on Exception {
      return {}; // bozuk / okunamayan dosya: boş başla (yalnızca ayar ve son açılanlar)
    }
  }

  /// O anki içeriği dosyaya yazar: önce geçici dosyaya, sonra taşı (yarım dosya olmaz).
  Future<void> _persist(Map<String, String> data) {
    final json = jsonEncode(data);
    final write = _writes.then((_) async {
      final file = await _file();
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(json, flush: true);
      await temp.rename(file.path);
    });
    _writes = write.catchError((Object _) {}); // bir hata sonraki yazmaları durdurmasın
    return write;
  }

  Future<String?> _legacyGet(String key) async {
    try {
      return await legacy?.getString(key);
    } on Object {
      return null; // eski depo yoksa / okunamıyorsa taşınacak bir şey yok
    }
  }

  Future<void> _legacyRemove(String key) async {
    try {
      await legacy?.remove(key);
    } on Object {
      // Silinemezse sorun değil; bir sonraki silmede yeniden denenir.
    }
  }
}

final keyValueStoreProvider = Provider<KeyValueStore>((ref) {
  if (!kIsWeb && Platform.isWindows) {
    // path_provider_windows'ta "cache" klasörü %LOCALAPPDATA%\<şirket>\<ürün> klasörüdür
    // (sistem kendiliğinden silmez; imzalar da orada). Eski Roaming kayıtları taşınır.
    return LocalFileKeyValueStore(getApplicationCacheDirectory, legacy: SharedPreferencesStore());
  }
  return SharedPreferencesStore();
});
