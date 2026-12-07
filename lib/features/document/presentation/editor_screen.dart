import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../app/router.dart';
import '../../../core/layout/breakpoints.dart';
import '../../../core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import '../../../l10n/app_localizations.dart';
import '../application/document_controller.dart';
import '../domain/edit_session.dart';
import 'viewer/pdf_canvas.dart';
import 'viewer/viewer_state.dart';
import 'widgets/document_info_panel.dart';
import 'widgets/page_indicator.dart';
import 'widgets/pdf_drop_target.dart';
import 'widgets/thumbnail_grid_sheet.dart';
import 'widgets/thumbnail_sidebar.dart';

// Düzenleyiciye özgü klavye kısayolları
class _ZoomInIntent extends Intent {
  const _ZoomInIntent();
}

class _ZoomOutIntent extends Intent {
  const _ZoomOutIntent();
}

class _FitPageIntent extends Intent {
  const _FitPageIntent();
}

class _CloseDocumentIntent extends Intent {
  const _CloseDocumentIntent();
}

/// Belge görüntüleme / düzenleme ekranı.
///
/// Yerleşim genişliğe göre seçilir:
/// - geniş (masaüstü): üst araç çubuğu, sol küçük resimler, ortada belge, sağda panel
/// - dar (telefon): üstte ince başlık, ortada belge, altta tek elle kullanılan araç çubuğu
class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({super.key});

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  final _viewer = ViewerState();
  bool? _showThumbnails; // null = ekran boyutuna göre varsayılan
  bool _showInfo = false;

  static final Map<ShortcutActivator, Intent> _shortcuts = {
    const SingleActivator(LogicalKeyboardKey.equal, control: true): const _ZoomInIntent(),
    const SingleActivator(LogicalKeyboardKey.add, control: true): const _ZoomInIntent(),
    const SingleActivator(LogicalKeyboardKey.numpadAdd, control: true): const _ZoomInIntent(),
    const SingleActivator(LogicalKeyboardKey.minus, control: true): const _ZoomOutIntent(),
    const SingleActivator(LogicalKeyboardKey.numpadSubtract, control: true): const _ZoomOutIntent(),
    const SingleActivator(LogicalKeyboardKey.digit0, control: true): const _FitPageIntent(),
    const SingleActivator(LogicalKeyboardKey.keyW, control: true): const _CloseDocumentIntent(),
    // macOS
    const SingleActivator(LogicalKeyboardKey.equal, meta: true): const _ZoomInIntent(),
    const SingleActivator(LogicalKeyboardKey.minus, meta: true): const _ZoomOutIntent(),
    const SingleActivator(LogicalKeyboardKey.digit0, meta: true): const _FitPageIntent(),
    const SingleActivator(LogicalKeyboardKey.keyW, meta: true): const _CloseDocumentIntent(),
  };

  @override
  void dispose() {
    _viewer.dispose();
    super.dispose();
  }

  /// Belgeyi kapatıp ana ekrana döner. (Kaydedilmemiş değişiklik kontrolü Özellik 2 ile gelecek.)
  void _closeDocument() {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop(); // PopScope belgeyi kapatır.
    } else {
      ref.read(documentControllerProvider.notifier).close();
      router.go(AppRoutes.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Başka bir belge açılınca sayfa göstergesini sıfırla.
    ref.listen<EditSession?>(documentControllerProvider, (previous, next) {
      if (previous?.primarySourceId != next?.primarySourceId) _viewer.currentPage.value = null;
    });

    final session = ref.watch(documentControllerProvider);
    final document = session == null ? null : ref.watch(pdfrxEngineProvider).documentOf(session.primarySourceId);
    if (session == null || document == null) return const Scaffold(body: SizedBox.shrink());

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) ref.read(documentControllerProvider.notifier).close();
      },
      child: Shortcuts(
        shortcuts: _shortcuts,
        child: Actions(
          actions: {
            _ZoomInIntent: CallbackAction<_ZoomInIntent>(onInvoke: (_) => _viewer.zoomIn()),
            _ZoomOutIntent: CallbackAction<_ZoomOutIntent>(onInvoke: (_) => _viewer.zoomOut()),
            _FitPageIntent: CallbackAction<_FitPageIntent>(onInvoke: (_) => _viewer.fitPage()),
            _CloseDocumentIntent: CallbackAction<_CloseDocumentIntent>(onInvoke: (_) => _closeDocument()),
          },
          child: PdfDropTarget(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final sizeClass = WindowSizeClass.fromWidth(constraints.maxWidth);
                return sizeClass.isCompact
                    ? _buildCompact(context, session, document)
                    : _buildWide(context, session, document, sizeClass);
              },
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- Masaüstü / tablet

  Widget _buildWide(BuildContext context, EditSession session, PdfDocument document, WindowSizeClass sizeClass) {
    final scheme = Theme.of(context).colorScheme;
    final showThumbnails = _showThumbnails ?? sizeClass.isExpanded;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _DesktopToolbar(
              title: session.primary.fileName,
              viewer: _viewer,
              pageCount: session.pageCount,
              thumbnailsVisible: showThumbnails,
              infoVisible: _showInfo,
              onClose: _closeDocument,
              onToggleThumbnails: () => setState(() => _showThumbnails = !showThumbnails),
              onToggleInfo: () => setState(() => _showInfo = !_showInfo),
            ),
            const Divider(height: 1),
            Expanded(
              child: Row(
                children: [
                  // Sol panel: küçük resimler (yumuşak açılıp kapanır)
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.centerLeft,
                    child: showThumbnails
                        ? Row(
                            children: [
                              ColoredBox(
                                color: scheme.surfaceContainerLow,
                                child: ThumbnailSidebar(
                                  document: document,
                                  pageCount: session.pageCount,
                                  viewer: _viewer,
                                ),
                              ),
                              const VerticalDivider(width: 1),
                            ],
                          )
                        : const SizedBox.shrink(),
                  ),
                  Expanded(
                    child: PdfCanvas(document: document, sourceId: session.primarySourceId, viewer: _viewer),
                  ),
                  // Sağ panel: özellikler / belge bilgisi
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.centerRight,
                    child: _showInfo
                        ? Row(
                            children: [
                              const VerticalDivider(width: 1),
                              SizedBox(
                                width: 280,
                                child: ColoredBox(
                                  color: scheme.surfaceContainerLow,
                                  child: DocumentInfoPanel(source: session.primary, pageCount: session.pageCount),
                                ),
                              ),
                            ],
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- Telefon

  Widget _buildCompact(BuildContext context, EditSession session, PdfDocument document) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: l10n.viewerCloseDocument,
          icon: const Icon(Icons.arrow_back),
          onPressed: _closeDocument,
        ),
        title: Text(session.primary.fileName, overflow: TextOverflow.ellipsis),
        titleTextStyle: Theme.of(context).textTheme.titleMedium,
        actions: [
          IconButton(
            tooltip: l10n.viewerDocumentInfo,
            icon: const Icon(Icons.info_outline),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              useSafeArea: true,
              builder: (_) => DocumentInfoPanel(source: session.primary, pageCount: session.pageCount),
            ),
          ),
        ],
      ),
      body: PdfCanvas(document: document, sourceId: session.primarySourceId, viewer: _viewer),
      // Başparmakla erişilebilen alt araç çubuğu
      bottomNavigationBar: BottomAppBar(
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            IconButton(
              tooltip: l10n.viewerPages,
              icon: const Icon(Icons.grid_view_rounded),
              onPressed: () => showThumbnailGridSheet(
                context,
                document: document,
                pageCount: session.pageCount,
                viewer: _viewer,
              ),
            ),
            const Spacer(),
            IconButton(tooltip: l10n.viewerZoomOut, icon: const Icon(Icons.zoom_out), onPressed: _viewer.zoomOut),
            PageIndicator(viewer: _viewer, pageCount: session.pageCount),
            IconButton(tooltip: l10n.viewerZoomIn, icon: const Icon(Icons.zoom_in), onPressed: _viewer.zoomIn),
            const Spacer(),
            IconButton(tooltip: l10n.viewerFitPage, icon: const Icon(Icons.fit_screen_outlined), onPressed: _viewer.fitPage),
          ],
        ),
      ),
    );
  }
}

/// Masaüstü üst araç çubuğu.
class _DesktopToolbar extends StatelessWidget {
  const _DesktopToolbar({
    required this.title,
    required this.viewer,
    required this.pageCount,
    required this.thumbnailsVisible,
    required this.infoVisible,
    required this.onClose,
    required this.onToggleThumbnails,
    required this.onToggleInfo,
  });

  final String title;
  final ViewerState viewer;
  final int pageCount;
  final bool thumbnailsVisible;
  final bool infoVisible;
  final VoidCallback onClose;
  final VoidCallback onToggleThumbnails;
  final VoidCallback onToggleInfo;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              IconButton(tooltip: '${l10n.viewerCloseDocument} (Ctrl+W)', icon: const Icon(Icons.arrow_back), onPressed: onClose),
              IconButton(
                tooltip: thumbnailsVisible ? l10n.viewerHideThumbnails : l10n.viewerShowThumbnails,
                isSelected: thumbnailsVisible,
                icon: const Icon(Icons.view_sidebar_outlined),
                selectedIcon: const Icon(Icons.view_sidebar),
                onPressed: onToggleThumbnails,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title, style: theme.textTheme.titleMedium, overflow: TextOverflow.ellipsis),
              ),
              IconButton(tooltip: '${l10n.viewerZoomOut} (Ctrl −)', icon: const Icon(Icons.zoom_out), onPressed: viewer.zoomOut),
              PageIndicator(viewer: viewer, pageCount: pageCount),
              IconButton(tooltip: '${l10n.viewerZoomIn} (Ctrl +)', icon: const Icon(Icons.zoom_in), onPressed: viewer.zoomIn),
              IconButton(
                tooltip: '${l10n.viewerFitPage} (Ctrl+0)',
                icon: const Icon(Icons.fit_screen_outlined),
                onPressed: viewer.fitPage,
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: l10n.viewerDocumentInfo,
                isSelected: infoVisible,
                icon: const Icon(Icons.info_outline),
                selectedIcon: const Icon(Icons.info),
                onPressed: onToggleInfo,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
