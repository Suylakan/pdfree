import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/settings/application/theme_mode_controller.dart';
import '../l10n/app_localizations.dart';
import 'router.dart';
import 'shortcuts/app_shortcuts.dart';
import 'theme/app_theme.dart';

/// Uygulamanın kökü: tema, dil ve yönlendirme burada bağlanır.
class PdfreeApp extends ConsumerWidget {
  const PdfreeApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeControllerProvider);

    return MaterialApp.router(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      routerConfig: router,
      // Arayüz dili Türkçe; İngilizce de hazır. Yeni dil = yeni ARB dosyası.
      locale: const Locale('tr'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      // Ctrl+O gibi her ekranda geçerli kısayollar.
      builder: (context, child) => AppShortcuts(child: child ?? const SizedBox()),
    );
  }
}
