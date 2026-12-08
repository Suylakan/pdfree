import 'package:material_ui/material_ui.dart';

import '../../../../l10n/app_localizations.dart';
import '../../domain/recent_file.dart';

/// Son açılan bir dosyanın satırı: ad, klasör, tarih, sayfa sayısı.
class RecentFileTile extends StatelessWidget {
  const RecentFileTile({
    required this.file,
    required this.onOpen,
    required this.onRemove,
    this.showLocation = true,
    super.key,
  });

  final RecentFile file;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  /// Klasör satırı gösterilsin mi? Mobil seçici kopyalarında klasör, uygulamanın
  /// özel önbellek yoludur; kullanıcıya bir anlam taşımadığı için gizlenir.
  final bool showLocation;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final materialL10n = MaterialLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;

    final details = [
      materialL10n.formatMediumDate(file.openedAt),
      if (file.pageCount != null) l10n.pageCount(file.pageCount!),
    ].join('  ·  ');

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      leading: CircleAvatar(
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: scheme.onSecondaryContainer,
        child: const Icon(Icons.picture_as_pdf_outlined),
      ),
      title: Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: showLocation
          ? Text('$details\n${file.directory}', maxLines: 2, overflow: TextOverflow.ellipsis)
          : Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
      isThreeLine: showLocation,
      trailing: IconButton(tooltip: l10n.homeRemoveRecent, icon: const Icon(Icons.close), onPressed: onRemove),
      onTap: onOpen,
    );
  }
}
