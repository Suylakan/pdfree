import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/storage/key_value_store.dart';

/// Açık / koyu / sistem teması tercihi (cihazda saklanır).
class ThemeModeController extends Notifier<ThemeMode> {
  static const storageKey = 'settings.theme_mode';

  @override
  ThemeMode build() {
    // Kayıtlı tercihi arka planda yükle; o gelene kadar sistem teması kullanılır.
    _load();
    return ThemeMode.system;
  }

  Future<void> _load() async {
    final saved = await ref.read(keyValueStoreProvider).getString(storageKey);
    final mode = ThemeMode.values.where((m) => m.name == saved).firstOrNull;
    if (mode != null && ref.mounted) state = mode;
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    await ref.read(keyValueStoreProvider).setString(storageKey, mode.name);
  }
}

final themeModeControllerProvider = NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);
