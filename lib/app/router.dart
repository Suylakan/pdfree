import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/document/application/document_controller.dart';
import '../features/document/presentation/editor_screen.dart';
import '../features/home/presentation/home_screen.dart';

/// Diyalog ve bildirimleri ekrandan bağımsız (ör. klavye kısayolundan) gösterebilmek için.
final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

abstract final class AppRoutes {
  static const home = '/';
  static const editor = '/editor';

  /// Resimlerden PDF oluşturma.
  static const convert = '/convert';

  /// Kamerayla belge tarama (Android / iOS).
  static const scan = '/scan';
}

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: AppRoutes.home,
    routes: [
      GoRoute(path: AppRoutes.home, builder: (context, state) => const HomeScreen()),
      GoRoute(path: AppRoutes.editor, builder: (context, state) => const EditorScreen()),
    ],
    // Açık belge yokken düzenleyiciye gidilemez.
    redirect: (context, state) {
      final docState = ref.read(documentControllerProvider);
      final hasDocument = docState.session != null || docState.busy != null;
      if (state.matchedLocation == AppRoutes.editor && !hasDocument) return AppRoutes.home;
      return null;
    },
  );
  ref.onDispose(router.dispose);
  return router;
});
