import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/file_picker_service.dart';
import '../../../core/storage/key_value_store.dart';
import '../data/recent_files_repository.dart';
import '../domain/recent_file.dart';

final recentFilesRepositoryProvider = Provider<RecentFilesRepository>(
  (ref) => RecentFilesRepository(
    ref.watch(keyValueStoreProvider),
    caseInsensitivePaths: Platform.isWindows || Platform.isMacOS,
    isTemporaryCopy: ref.watch(pickerCopiesProvider).isCopy,
  ),
);

/// Ana ekrandaki "Son açılanlar" listesinin durumu.
class RecentFilesController extends AsyncNotifier<List<RecentFile>> {
  RecentFilesRepository get _repo => ref.read(recentFilesRepositoryProvider);
  PickerCopies get _copies => ref.read(pickerCopiesProvider);

  /// Testlerde zamanı sabitlemek için değiştirilebilir.
  DateTime Function() clock = DateTime.now;

  @override
  Future<List<RecentFile>> build() => ref.watch(recentFilesRepositoryProvider).load();

  Future<void> recordOpened({required String path, required String name, int? pageCount}) async {
    final repo = _repo;
    final openedAt = clock();
    // Mobil seçici kopyalarında boyut da saklanır: aynı belgenin tekrar seçilen
    // kopyası (ad + boyut) listede ikinci bir satır oluşturmaz.
    final size = _copies.isCopy(path) ? await _sizeOf(path) : null;
    final entry = RecentFile(path: path, name: name, openedAt: openedAt, pageCount: pageCount, fileSize: size);
    return _update((list) => repo.withOpened(list, entry));
  }

  Future<void> remove(String path) {
    final repo = _repo;
    return _update((list) => repo.without(list, path));
  }

  /// Listeyi temizler. Mobilde seçicinin önbellekteki tüm kopyaları da silinir
  /// (ana ekrandan çağrılır; o sırada açık belge ya da süren seçim yoktur).
  Future<void> clear() async {
    final copies = _copies;
    await _update((_) => const []);
    await copies.clearAll();
  }

  Future<void> _update(List<RecentFile> Function(List<RecentFile> current) change) async {
    if (!ref.mounted) return;
    // Depoyu beklemeden ÖNCE al: await sonrasında sağlayıcı kapanmış olabilir.
    final repo = _repo;
    final copies = _copies;
    final current = await future;
    if (!ref.mounted) return;
    final next = change(current);
    state = AsyncData(next);
    await repo.save(next);
    await _deleteDroppedCopies(copies, current, next);
  }

  /// Listeden düşen seçici kopyaları (tekrarlar, sınırı aşanlar, kaldırılanlar)
  /// artık hiçbir yerden açılamaz: cihazda yer kaplamasınlar. Masaüstünde bir şey yapmaz.
  static Future<void> _deleteDroppedCopies(PickerCopies copies, List<RecentFile> before, List<RecentFile> after) async {
    final kept = {for (final f in after) f.path};
    for (final f in before) {
      if (!kept.contains(f.path) && copies.isCopy(f.path)) await copies.delete(f.path);
    }
  }

  static Future<int?> _sizeOf(String path) async {
    try {
      return await File(path).length();
    } on FileSystemException {
      return null;
    }
  }
}

final recentFilesControllerProvider = AsyncNotifierProvider<RecentFilesController, List<RecentFile>>(
  RecentFilesController.new,
);
