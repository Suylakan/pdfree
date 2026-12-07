import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../l10n/app_localizations.dart';
import 'viewer_state.dart';

/// Belgenin kaydırılabilir, yakınlaştırılabilir ana görünümü (pdfrx PdfViewer).
///
/// Sayfalar parça parça ve yalnızca görünür olanlar çizilir; 100+ sayfalı
/// belgelerde de akıcı kalır. PDFium işi pdfrx'in arka plan isolate'indedir.
class PdfCanvas extends StatelessWidget {
  const PdfCanvas({required this.document, required this.sourceId, required this.viewer, super.key});

  final PdfDocument document;
  final String sourceId;
  final ViewerState viewer;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);

    return PdfViewer(
      // Belgenin ömrünü pdfrx değil biz yönetiriz (autoDispose: false).
      // Anahtar = oturum kimliği: aynı dosya yeniden açılsa da görüntüleyici yenilenir.
      PdfDocumentRefDirect(document, autoDispose: false, key: PdfDocumentRefKey(sourceId)),
      controller: viewer.controller,
      params: PdfViewerParams(
        backgroundColor: scheme.surfaceContainerHigh,
        pageDropShadow: BoxShadow(
          color: scheme.shadow.withValues(alpha: 0.18),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
        onPageChanged: (pageNumber) => viewer.currentPage.value = pageNumber,
        onViewerReady: (document, controller) => viewer.currentPage.value ??= 1,
        loadingBannerBuilder: (context, bytesDownloaded, totalBytes) => const Center(child: CircularProgressIndicator()),
        // Varsayılan hata bandı pub.dev'e bağlantı içeriyor; çevrimdışı ilkemiz gereği kendi bandımızı kullanıyoruz.
        errorBannerBuilder: (context, error, stackTrace, documentRef) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 48, color: scheme.error),
              const SizedBox(height: 12),
              Text(l10n.errorOpenFailed, style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
        ),
      ),
    );
  }
}
