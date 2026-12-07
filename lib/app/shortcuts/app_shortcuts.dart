import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/document/presentation/open_pdf_flow.dart';
import '../router.dart';

/// "PDF aç" isteği (Ctrl+O / ⌘O).
class OpenPdfIntent extends Intent {
  const OpenPdfIntent();
}

/// Her ekranda geçerli klavye kısayolları.
///
/// Ekrana özgü kısayollar (yakınlaştırma, belgeyi kapatma vb.) ilgili ekranda tanımlanır.
class AppShortcuts extends ConsumerWidget {
  const AppShortcuts({required this.child, super.key});

  final Widget child;

  static const Map<ShortcutActivator, Intent> shortcuts = {
    SingleActivator(LogicalKeyboardKey.keyO, control: true): OpenPdfIntent(),
    SingleActivator(LogicalKeyboardKey.keyO, meta: true): OpenPdfIntent(),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Shortcuts(
      shortcuts: shortcuts,
      child: Actions(
        actions: {
          OpenPdfIntent: CallbackAction<OpenPdfIntent>(
            onInvoke: (_) {
              // Navigator'ın altındaki bağlam: diyalog ve gezinme için gerekli.
              final navigatorContext = rootNavigatorKey.currentContext;
              if (navigatorContext != null) openPdf(ref, navigatorContext);
              return null;
            },
          ),
        },
        // Hiçbir alan odakta değilken de kısayolların çalışması için.
        child: Focus(autofocus: true, child: child),
      ),
    );
  }
}
