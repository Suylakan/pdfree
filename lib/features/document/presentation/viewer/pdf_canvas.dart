import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../annotate/application/editor_tools.dart';
import '../../../annotate/presentation/page_overlay_layer.dart';
import '../../../edit_text/application/text_line_edit.dart';
import '../../../forms/application/form_providers.dart';
import '../../../forms/presentation/form_field_layer.dart';
import '../editor_screen.dart' show isTypingInTextField;
import 'viewer_state.dart';

/// Belgenin kaydırılabilir, yakınlaştırılabilir ana görünümü (pdfrx PdfViewer)
/// + her sayfanın üstünde işaretleme katmanı.
///
/// Sayfalar parça parça ve yalnızca görünür olanlar çizilir; 100+ sayfalı
/// belgelerde de akıcı kalır. PDFium işi pdfrx'in arka plan isolate'indedir.
class PdfCanvas extends ConsumerWidget {
  const PdfCanvas({required this.document, required this.viewId, required this.viewer, super.key});

  /// Birleşik görünüm belgesi (silme/sıralama/döndürme anında yansır).
  final PdfDocument document;
  final String viewId;
  final ViewerState viewer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final tool = ref.watch(editorToolProvider);
    final hasSelection = ref.watch(overlaySelectionProvider) != null;

    return PdfViewer(
      // Belgenin ömrünü pdfrx değil biz yönetiriz (autoDispose: false).
      PdfDocumentRefDirect(document, autoDispose: false, key: PdfDocumentRefKey(viewId)),
      controller: viewer.controller,
      initialPageNumber: viewer.currentPage.value ?? 1,
      params: PdfViewerParams(
        backgroundColor: scheme.surfaceContainerHigh,
        pageDropShadow: BoxShadow(
          color: scheme.shadow.withValues(alpha: 0.18),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
        // Kaydırma hep açık. Çizim / taşıma sürüklemelerini sayfa katmanı isabet testiyle zaten
        // sahiplenir; görüntüleyici yalnızca katmanın bıraktığını ya da ilettiğini alır (sayfa
        // arası boşluk, not/metin modu, izleme dörtgeni, iki parmak). Kapatılsaydı izleme
        // dörtgeniyle ve iki parmakla kaydırma da ölürdü.
        panEnabled: true,
        // Metin seçimi yalnızca "seç" modunda (çizerken metin seçilmesin).
        textSelectionParams: PdfTextSelectionParams(enabled: tool == EditorTool.select && !hasSelection),
        onPageChanged: (pageNumber) => viewer.currentPage.value = pageNumber,
        onViewerReady: (document, controller) => viewer.currentPage.value ??= 1,
        // Bir metin alanına yazılırken Boşluk, oklar, Home/End, Ctrl+A/C görüntüleyiciye değil
        // alana gider (false = görüntüleyici tuşu işlemez).
        onKey: (params, key, isRealKeyPress) => isTypingInTextField() ? false : null,
        // Boş alana dokununca seçimi kaldır ve yerinde form düzenlemesini bitir.
        onGeneralTap: (context, controller, details) {
          if (details.type == PdfViewerGeneralTapType.tap && ref.read(formEditingProvider) != null) {
            FocusManager.instance.primaryFocus?.unfocus();
            ref.read(formEditingProvider.notifier).stop();
          }
          if (details.type == PdfViewerGeneralTapType.tap) ref.read(textLineEditProvider.notifier).finish();
          if (details.type == PdfViewerGeneralTapType.tap && hasSelection) {
            ref.read(overlaySelectionProvider.notifier).clear();
            return true;
          }
          return false;
        },
        // Her sayfanın üstüne işaretleme katmanı (içerikleri oturumdan kendisi izler). Katman,
        // yuttuğu tekerlek / izleme dörtgeni / iki parmak hareketini denetleyiciye iletir.
        pageOverlaysBuilder: (context, pageRectInViewer, page) => [
          // Form alanları en altta: işaretleme katmanı boş yerlerde isabeti ona bırakır.
          Positioned.fill(
            child: FormFieldLayer(page: page, pageIndex: page.pageNumber - 1, size: pageRectInViewer.size),
          ),
          Positioned.fill(
            child: PageOverlayLayer(
              page: page,
              pageIndex: page.pageNumber - 1,
              size: pageRectInViewer.size,
              viewerController: viewer.controller,
            ),
          ),
        ],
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
