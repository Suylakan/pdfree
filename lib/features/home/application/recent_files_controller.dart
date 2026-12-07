import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/key_value_store.dart';
import '../data/recent_files_repository.dart';
import '../domain/recent_file.dart';

final recentFilesRepositoryProvider = Provider<RecentFilesRepository>(
  (ref) => RecentFilesRepository(
    ref.watch(keyValueStoreProvider),
    caseInsensitivePaths: Platform.isWindows || Platform.isMacOS,
  ),
);

/// Ana ekrandaki "Son açılanlar" listesinin durumu.
class RecentFilesController extends AsyncNotifier<List<RecentFile>> {
  RecentFilesRepository get _repo => ref.read(recentFilesRepositoryProvider);

  /// Testlerde zamanı sabitlemek için değiştirilebilir.
  DateTime Function() clock = DateTime.now;

  @override
  Future<List<RecentFile>> build() => ref.watch(recentFilesRepositoryProvider).load();

  Future<void> recordOpened({required String path, required String name, int? pageCount}) {
    final repo = _repo;
    final entry = RecentFile(path: path, name: name, openedAt: clock(), pageCount: pageCount);
    return _update((list) => repo.withOpened(list, entry));
  }

  Future<void> remove(String path) {
    final repo = _repo;
    return _update((list) => repo.without(list, path));
  }

  Future<void> clear() => _update((_) => const []);

  Future<void> _update(List<RecentFile> Function(List<RecentFile> current) change) async {
    // Depoyu beklemeden ÖNCE al: await sonrasında sağlayıcı kapanmış olabilir.
    final repo = _repo;
    final current = await future;
    if (!ref.mounted) return;
    final next = change(current);
    state = AsyncData(next);
    await repo.save(next);
  }
}

final recentFilesControllerProvider = AsyncNotifierProvider<RecentFilesController, List<RecentFile>>(
  RecentFilesController.new,
);
