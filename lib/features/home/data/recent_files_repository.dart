import 'dart:convert';

import 'package:path/path.dart' as p;

import '../../../core/storage/key_value_store.dart';
import '../domain/recent_file.dart';

/// Son açılan dosyaları cihazdaki küçük depoda JSON olarak tutar.
class RecentFilesRepository {
  RecentFilesRepository(
    this._store, {
    this.maxEntries = 15,
    this.caseInsensitivePaths = false,
    this.isTemporaryCopy = _never,
  });

  static const storageKey = 'recent_files.v1';

  final KeyValueStore _store;
  final int maxEntries;

  /// Windows/macOS dosya sistemleri büyük-küçük harf duyarsızdır.
  final bool caseInsensitivePaths;

  /// Yol, mobil dosya seçicinin önbellek kopyası mı? (Masaüstünde hep `false`.)
  final bool Function(String path) isTemporaryCopy;

  static bool _never(String _) => false;

  Future<List<RecentFile>> load() async {
    final raw = await _store.getString(storageKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      // Bozuk kayıtlar sessizce atlanır; liste asla uygulamayı çökertmez.
      return decoded.map(RecentFile.tryFromJson).whereType<RecentFile>().toList(growable: false);
    } on FormatException {
      return const [];
    }
  }

  Future<void> save(List<RecentFile> files) =>
      _store.setString(storageKey, jsonEncode([for (final f in files) f.toJson()]));

  /// [file]'ı listenin başına koyar; aynı dosya varsa eskisini siler, sınırı uygular.
  List<RecentFile> withOpened(List<RecentFile> current, RecentFile file) {
    final key = normalize(file.path);
    return [
      file,
      ...current.where((f) => normalize(f.path) != key && !_sameCopiedDocument(f, file)),
    ].take(maxEntries).toList(growable: false);
  }

  /// Mobilde seçici aynı belgeyi her seferinde yeni bir önbellek yoluna kopyalar:
  /// iki kopya, adları ve boyutları aynıysa aynı belge sayılır.
  bool _sameCopiedDocument(RecentFile a, RecentFile b) =>
      a.fileSize != null &&
      a.fileSize == b.fileSize &&
      a.name == b.name &&
      isTemporaryCopy(a.path) &&
      isTemporaryCopy(b.path);

  List<RecentFile> without(List<RecentFile> current, String path) {
    final key = normalize(path);
    return current.where((f) => normalize(f.path) != key).toList(growable: false);
  }

  /// Aynı dosyanın farklı yazımlarını (ör. `C:\a\..\b.pdf`) eşler.
  String normalize(String path) {
    final n = p.normalize(path);
    return caseInsensitivePaths ? n.toLowerCase() : n;
  }
}
