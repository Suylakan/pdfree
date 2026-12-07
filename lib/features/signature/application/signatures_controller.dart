import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/signature_repository.dart';
import '../domain/saved_signature.dart';

/// Kayıtlı imzalar (en yeni başta).
class SignaturesController extends AsyncNotifier<List<SavedSignature>> {
  @override
  Future<List<SavedSignature>> build() => ref.watch(signatureRepositoryProvider).load();

  Future<void> add(SavedSignature signature) => _update(
    (list) => [signature, ...list.where((s) => s.id != signature.id)].take(SignatureRepository.maxSignatures).toList(),
  );

  Future<void> remove(String id) => _update((list) => list.where((s) => s.id != id).toList());

  Future<void> _update(List<SavedSignature> Function(List<SavedSignature>) change) async {
    final repo = ref.read(signatureRepositoryProvider);
    final current = await future;
    if (!ref.mounted) return;
    final next = change(current);
    state = AsyncData(next);
    await repo.save(next);
  }
}

final signaturesControllerProvider = AsyncNotifierProvider<SignaturesController, List<SavedSignature>>(
  SignaturesController.new,
);
