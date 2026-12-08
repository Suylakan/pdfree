import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import 'breakpoints.dart';

/// Seçenek penceresi açar: dar ekranda (telefon) tek elle kullanılabilen alt sayfa,
/// geniş ekranda (masaüstü / tablet) iletişim kutusu.
///
/// [builder] ikinci parametrede alt sayfa mı (`true`) yoksa iletişim kutusu mu
/// olduğunu alır; içerik genellikle bir [AdaptivePanel]'dir.
Future<T?> showAdaptivePanel<T>(BuildContext context, {required Widget Function(BuildContext, bool asSheet) builder}) {
  final compact = WindowSizeClass.fromWidth(MediaQuery.sizeOf(context).width).isCompact;
  if (compact) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => builder(context, true),
    );
  }
  return showDialog<T>(context: context, builder: (context) => builder(context, false));
}

/// Başlık + seçenekler + birincil eylem. Alt sayfada eylem düğmesi altta, başparmak
/// erişiminde; iletişim kutusunda "İptal" ile birlikte sağ altta (Enter ile onaylanır).
class AdaptivePanel extends StatelessWidget {
  const AdaptivePanel({
    super.key,
    required this.asSheet,
    required this.title,
    required this.icon,
    required this.actionLabel,
    required this.onAction,
    required this.children,
  });

  final bool asSheet;
  final String title;
  final IconData icon;
  final String actionLabel;
  final VoidCallback onAction;

  /// Seçenekler; yatay boşluğu kendileri verir (bkz. [AdaptivePanel.sectionPadding]).
  final List<Widget> children;

  /// Bölüm başlıkları ve düğmeler için yatay iç boşluk.
  static const EdgeInsets sectionPadding = EdgeInsets.symmetric(horizontal: 24);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final body = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    if (!asSheet) {
      return AlertDialog(
        icon: Icon(icon),
        title: Text(title),
        scrollable: true,
        contentPadding: const EdgeInsets.only(top: 16, bottom: 8),
        content: SizedBox(width: 420, child: body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
          FilledButton(autofocus: true, onPressed: onAction, child: Text(actionLabel)),
        ],
      );
    }
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: sectionPadding,
          child: Row(
            children: [
              Icon(icon, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Flexible(child: SingleChildScrollView(child: body)),
        Padding(
          padding: sectionPadding.copyWith(top: 12, bottom: 16),
          child: FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: onAction,
            child: Text(actionLabel),
          ),
        ),
      ],
    );
  }
}

/// Seçenek bölümünün küçük başlığı (ör. "Biçim", "Çözünürlük").
class PanelSectionLabel extends StatelessWidget {
  const PanelSectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: AdaptivePanel.sectionPadding.copyWith(top: 12, bottom: 8),
      child: Text(text, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
    );
  }
}
