import 'package:material_ui/material_ui.dart';

/// Material 3 tabanlı açık / koyu tema.
abstract final class AppTheme {
  /// Marka rengi: PDF ile özdeşleşen sıcak kırmızı. Diğer tüm renkler bundan türetilir.
  static const Color seed = Color(0xFFD9483B);

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    return ThemeData(
      colorScheme: scheme,
      visualDensity: VisualDensity.adaptivePlatformDensity,
      // Yumuşak sayfa geçişleri (iOS/macOS kendi varsayılan geçişini korur)
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          ...const PageTransitionsTheme().builders,
          TargetPlatform.android: const FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: const FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: const FadeForwardsPageTransitionsBuilder(),
        },
      ),
      tooltipTheme: const TooltipThemeData(waitDuration: Duration(milliseconds: 500)),
    );
  }
}
