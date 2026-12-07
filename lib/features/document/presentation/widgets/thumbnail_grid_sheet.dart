import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../l10n/app_localizations.dart';
import '../viewer/viewer_state.dart';
import 'page_thumbnail.dart';

/// Mobil: alttan açılan, sayfaların ızgara görünümü. Dokununca o sayfaya gider.
Future<void> showThumbnailGridSheet(
  BuildContext context, {
  required PdfDocument document,
  required int pageCount,
  required ViewerState viewer,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        final l10n = AppLocalizations.of(context);
        final current = viewer.currentPage.value;
        return Column(
          children: [
            Text(l10n.viewerPages, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Expanded(
              child: GridView.builder(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 140,
                  childAspectRatio: 0.68,
                ),
                itemCount: pageCount,
                itemBuilder: (context, index) => PageThumbnail(
                  document: document,
                  pageNumber: index + 1,
                  selected: current == index + 1,
                  onTap: () {
                    Navigator.of(context).pop();
                    viewer.goToPage(index + 1);
                  },
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
