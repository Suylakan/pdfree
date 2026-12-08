import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/files/file_picker_service.dart';
import '../../../../core/pdf/models/source_document.dart';
import '../../../../core/utils/format.dart';
import '../../../../l10n/app_localizations.dart';

/// Belge bilgileri. Masaüstünde sağ panelde, mobilde alt panelde gösterilir.
/// (Sonraki özelliklerde araç seçenekleri de bu panele gelecek.)
class DocumentInfoPanel extends ConsumerWidget {
  const DocumentInfoPanel({required this.source, required this.pageCount, super.key});

  final SourceDocument source;
  final int pageCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    // Mobil seçici kopyasının yolu uygulamanın özel önbelleğidir: kullanıcıya anlamsız, gösterilmez.
    final showLocation = !ref.watch(pickerCopiesProvider).isCopy(source.path);
    final rows = <(String, String)>[
      (l10n.infoFileName, source.fileName),
      if (showLocation) (l10n.infoLocation, source.path),
      (l10n.infoPageCount, '$pageCount'),
      (l10n.infoFileSize, formatBytes(source.fileSize, locale: locale)),
      (l10n.infoEncrypted, source.isEncrypted ? l10n.yes : l10n.no),
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      shrinkWrap: true,
      children: [
        Text(l10n.viewerDocumentInfo, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        for (final (label, value) in rows) _InfoRow(label: label, value: value),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 2),
          SelectableText(value, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }
}
