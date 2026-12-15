import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../forms/application/form_providers.dart';
import '../../../ocr/presentation/ocr_flow.dart';
import '../../../security/presentation/password_protect_dialog.dart';
import '../../application/document_controller.dart';

/// Düzenleyicideki "Diğer işlemler" (⋮) menüsü: sıkıştırma, resim olarak kaydetme,
/// şifre koruma, form alanı vurgusu ve (telefonda) belge bilgisi.
class MoreActionsMenu extends ConsumerWidget {
  const MoreActionsMenu({
    required this.onCompress,
    required this.onExportImages,
    required this.onRecognize,
    this.onShowInfo,
    super.key,
  });

  final VoidCallback onCompress;
  final VoidCallback onExportImages;

  /// Metni tanı (OCR).
  final VoidCallback onRecognize;

  /// Yalnızca telefonda (masaüstünde bilgi paneli ayrı düğmede).
  final VoidCallback? onShowInfo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final docState = ref.watch(documentControllerProvider);
    final session = docState.session;
    final idle = docState.busy == null;
    final protected = session?.isProtected ?? false;
    final hasForm =
        session != null && (ref.watch(formInfoProvider(session.primarySourceId)).value?.hasFillableFields ?? false);
    final highlight = ref.watch(formHighlightProvider);

    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          leadingIcon: const Icon(Icons.find_in_page_outlined),
          onPressed: idle ? onRecognize : null,
          child: Text('${l10n.ocrAction}…'),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.notes_outlined),
          onPressed: idle ? () => showDocumentText(ref, context) : null,
          child: Text(l10n.documentTextAction),
        ),
        const Divider(height: 8),
        MenuItemButton(
          leadingIcon: const Icon(Icons.compress),
          onPressed: idle ? onCompress : null,
          child: Text('${l10n.compressTitle}…'),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.image_outlined),
          onPressed: idle ? onExportImages : null,
          child: Text('${l10n.exportImages}…'),
        ),
        const Divider(height: 8),
        MenuItemButton(
          leadingIcon: Icon(protected ? Icons.key_outlined : Icons.lock_outline),
          onPressed: idle ? () => protectWithPassword(ref, context) : null,
          child: Text(protected ? l10n.securityChange : l10n.securityProtect),
        ),
        if (protected)
          MenuItemButton(
            leadingIcon: const Icon(Icons.lock_open_outlined),
            onPressed: idle ? () => removePassword(ref, context) : null,
            child: Text(l10n.securityRemove),
          ),
        if (hasForm) ...[
          const Divider(height: 8),
          CheckboxMenuButton(
            value: highlight,
            onChanged: (_) => ref.read(formHighlightProvider.notifier).toggle(),
            child: Text(l10n.formHighlight),
          ),
        ],
        if (onShowInfo != null) ...[
          const Divider(height: 8),
          MenuItemButton(
            leadingIcon: const Icon(Icons.info_outline),
            onPressed: onShowInfo,
            child: Text(l10n.viewerDocumentInfo),
          ),
        ],
      ],
      builder: (context, controller, _) => IconButton(
        tooltip: l10n.menuMore,
        icon: const Icon(Icons.more_vert),
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

/// Belgede doldurulabilir alan varsa üstte beliren, kapatılabilir bilgi şeridi.
class FormFieldsBanner extends ConsumerStatefulWidget {
  const FormFieldsBanner({required this.sourceId, super.key});

  /// Ana belgenin kaynak kimliği (başka belgeye geçince şerit yeniden gösterilir).
  final String sourceId;

  @override
  ConsumerState<FormFieldsBanner> createState() => _FormFieldsBannerState();
}

class _FormFieldsBannerState extends ConsumerState<FormFieldsBanner> {
  String? _dismissedFor;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final hasForm = ref.watch(formInfoProvider(widget.sourceId)).value?.hasFillableFields ?? false;
    final visible = hasForm && _dismissedFor != widget.sourceId;
    final highlight = ref.watch(formHighlightProvider);
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: !visible
          ? const SizedBox(width: double.infinity)
          : Material(
              color: scheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
                child: Row(
                  children: [
                    Icon(Icons.edit_note, color: scheme.onSecondaryContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(l10n.formBanner, style: TextStyle(color: scheme.onSecondaryContainer)),
                    ),
                    TextButton.icon(
                      onPressed: () => ref.read(formHighlightProvider.notifier).toggle(),
                      icon: Icon(highlight ? Icons.check_box : Icons.check_box_outline_blank),
                      label: Text(l10n.formHighlight),
                    ),
                    IconButton(
                      tooltip: l10n.actionClose,
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _dismissedFor = widget.sourceId),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
