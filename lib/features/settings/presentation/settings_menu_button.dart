import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../application/theme_mode_controller.dart';

/// Ana ekrandaki ayarlar menüsü: tema seçimi ve lisanslar.
class SettingsMenuButton extends ConsumerWidget {
  const SettingsMenuButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final current = ref.watch(themeModeControllerProvider);

    MenuItemButton themeItem(ThemeMode mode, String label, IconData icon) => MenuItemButton(
      leadingIcon: Icon(icon),
      trailingIcon: current == mode ? const Icon(Icons.check, size: 18) : null,
      onPressed: () => ref.read(themeModeControllerProvider.notifier).set(mode),
      child: Text(label),
    );

    return MenuAnchor(
      menuChildren: [
        SubmenuButton(
          leadingIcon: const Icon(Icons.palette_outlined),
          menuChildren: [
            themeItem(ThemeMode.system, l10n.themeSystem, Icons.brightness_auto_outlined),
            themeItem(ThemeMode.light, l10n.themeLight, Icons.light_mode_outlined),
            themeItem(ThemeMode.dark, l10n.themeDark, Icons.dark_mode_outlined),
          ],
          child: Text(l10n.settingsTheme),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.gavel_outlined),
          onPressed: () => showLicensePage(context: context, applicationName: l10n.appTitle),
          child: Text(l10n.aboutLicenses),
        ),
      ],
      builder: (context, controller, _) => IconButton(
        icon: const Icon(Icons.more_vert),
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}
