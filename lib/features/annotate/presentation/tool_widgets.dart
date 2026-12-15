import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../../document/application/document_controller.dart';
import '../application/editor_tools.dart';
import 'annotation_dialogs.dart';

/// Araç simgesi ve adı.
({IconData icon, String label}) toolInfo(AppLocalizations l10n, EditorTool tool) => switch (tool) {
  EditorTool.select => (icon: Icons.near_me_outlined, label: l10n.toolSelect),
  EditorTool.highlight => (icon: Icons.border_color_outlined, label: l10n.toolHighlight),
  EditorTool.underline => (icon: Icons.format_underlined, label: l10n.toolUnderline),
  EditorTool.strikeout => (icon: Icons.format_strikethrough, label: l10n.toolStrikeout),
  EditorTool.ink => (icon: Icons.gesture, label: l10n.toolInk),
  EditorTool.note => (icon: Icons.sticky_note_2_outlined, label: l10n.toolNote),
  EditorTool.text => (icon: Icons.title, label: l10n.toolText),
  EditorTool.editText => (icon: Icons.edit_note, label: l10n.toolEditText),
};

/// Araç düğmeleri (+ resim ve imza eylemleri). Masaüstü üst çubukta ve mobil araç şeridinde kullanılır.
class AnnotationToolButtons extends ConsumerWidget {
  const AnnotationToolButtons({required this.onInsertImage, required this.onInsertSignature, super.key});

  final VoidCallback onInsertImage;
  final VoidCallback onInsertSignature;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final current = ref.watch(editorToolProvider);
    final settings = ref.watch(toolSettingsProvider);
    final controller = ref.read(editorToolProvider.notifier);

    Widget toolButton(EditorTool tool) {
      final info = toolInfo(l10n, tool);
      final selected = current == tool;
      return Tooltip(
        message: info.label,
        child: IconButton(
          isSelected: selected,
          style: IconButton.styleFrom(
            backgroundColor: selected ? Theme.of(context).colorScheme.secondaryContainer : null,
          ),
          icon: tool == EditorTool.select
              ? Icon(info.icon)
              : Icon(info.icon, color: selected ? Color(settings.colorFor(tool)).withValues(alpha: 1) : null),
          onPressed: () {
            ref.read(overlaySelectionProvider.notifier).clear();
            controller.toggle(tool);
          },
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final tool in EditorTool.values) toolButton(tool),
        Tooltip(
          message: l10n.toolImage,
          child: IconButton(icon: const Icon(Icons.add_photo_alternate_outlined), onPressed: onInsertImage),
        ),
        Tooltip(
          message: l10n.toolSignature,
          child: IconButton(icon: const Icon(Icons.draw_outlined), onPressed: onInsertSignature),
        ),
      ],
    );
  }
}

/// Etkin aracın seçenekleri (renk, kalınlık, yazı boyutu) veya seçili içerik eylemleri.
/// Masaüstünde sağ panelde, mobilde alt panelde gösterilir.
class ToolOptionsPanel extends ConsumerWidget {
  const ToolOptionsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tool = ref.watch(editorToolProvider);
    final settings = ref.watch(toolSettingsProvider);
    final selection = ref.watch(overlaySelectionProvider);
    final update = ref.read(toolSettingsProvider.notifier).update;
    final info = toolInfo(l10n, tool);

    final hint = switch (tool) {
      EditorTool.ink => l10n.toolHintInk,
      EditorTool.highlight || EditorTool.underline || EditorTool.strikeout => l10n.toolHintMarkup,
      EditorTool.note || EditorTool.text => l10n.toolHintTap,
      EditorTool.editText => l10n.toolHintEditText,
      EditorTool.select => null,
    };

    return ListView(
      padding: const EdgeInsets.all(16),
      shrinkWrap: true,
      children: [
        Row(
          children: [
            Icon(info.icon, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(info.label, style: theme.textTheme.titleMedium)),
          ],
        ),
        if (hint != null) ...[
          const SizedBox(height: 6),
          Text(hint, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
        if (tool != EditorTool.select && tool != EditorTool.editText) ...[
          const SizedBox(height: 16),
          Text(l10n.toolColor, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          ColorPaletteRow(
            selected: settings.colorFor(tool),
            onSelected: (c) => update((s) => s.withColor(tool, c)),
          ),
        ],
        if (tool == EditorTool.ink) ...[
          const SizedBox(height: 16),
          Text(l10n.toolThickness, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              for (final w in ToolSettings.inkWidths)
                ChoiceChip(
                  label: Container(
                    width: 28,
                    height: w.clamp(1, 8),
                    decoration: BoxDecoration(
                      color: Color(settings.inkColor),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  selected: settings.inkWidth == w,
                  onSelected: (_) => update((s) => s.withInkWidth(w)),
                ),
            ],
          ),
        ],
        if (tool == EditorTool.text) ...[
          const SizedBox(height: 16),
          Text(l10n.toolFontSize, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              for (final size in ToolSettings.fontSizes)
                ChoiceChip(
                  label: Text(size.toStringAsFixed(0)),
                  selected: settings.fontSize == size,
                  onSelected: (_) => update((s) => s.withFontSize(size)),
                ),
            ],
          ),
        ],
        if (selection != null) ...[
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            onPressed: () {
              ref.read(overlaySelectionProvider.notifier).clear();
              ref.read(documentControllerProvider.notifier).removeOverlay(selection.pageId, selection.overlayId);
            },
            icon: const Icon(Icons.delete_outline),
            label: Text(l10n.overlayDelete),
          ),
        ],
      ],
    );
  }
}
