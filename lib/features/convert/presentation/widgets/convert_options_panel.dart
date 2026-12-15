import 'package:material_ui/material_ui.dart';

import '../../../../l10n/app_localizations.dart';
import '../../domain/convert_layout.dart';

/// Sayfa boyutu ve kenar boşluğu seçimi (telefonda alt sayfada, masaüstünde yan panelde).
class ConvertOptionsPanel extends StatelessWidget {
  const ConvertOptionsPanel({required this.options, required this.onChanged, super.key});

  final ConvertOptions options;
  final ValueChanged<ConvertOptions> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final heading = theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.convertPageSize, style: heading),
        const SizedBox(height: 8),
        SegmentedButton<ConvertPageSize>(
          showSelectedIcon: false,
          segments: [
            // A4 / Letter standart adlardır; çevrilmez.
            const ButtonSegment(value: ConvertPageSize.a4, label: Text('A4')),
            const ButtonSegment(value: ConvertPageSize.letter, label: Text('Letter')),
            ButtonSegment(
              value: ConvertPageSize.fitImage,
              label: Text(l10n.convertFitImage, overflow: TextOverflow.ellipsis),
            ),
          ],
          selected: {options.pageSize},
          onSelectionChanged: (value) => onChanged(options.copyWith(pageSize: value.first)),
        ),
        const SizedBox(height: 20),
        Text(l10n.convertMargin, style: heading),
        const SizedBox(height: 8),
        SegmentedButton<ConvertMargin>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: ConvertMargin.none, label: Text(l10n.convertMarginNone)),
            ButtonSegment(value: ConvertMargin.narrow, label: Text(l10n.convertMarginSmall)),
            ButtonSegment(value: ConvertMargin.normal, label: Text(l10n.convertMarginNormal)),
          ],
          selected: {options.margin},
          onSelectionChanged: (value) => onChanged(options.copyWith(margin: value.first)),
        ),
        const SizedBox(height: 12),
        // Kendi Material'ı: renkli panel zemininde dokunma efekti görünsün.
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: options.recognizeText,
            onChanged: (value) => onChanged(options.copyWith(recognizeText: value)),
            title: Text(l10n.convertOcr),
          ),
        ),
      ],
    );
  }
}
