import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../viewer/viewer_state.dart';
import 'page_thumbnail.dart';

/// Masaüstü sol panel: dikey küçük resim listesi.
///
/// `ListView.builder` + sabit öğe yüksekliği: yalnızca görünen küçük resimler
/// oluşturulur, 500 sayfada bile hafif kalır. Geçerli sayfa görünür tutulur.
class ThumbnailSidebar extends StatefulWidget {
  const ThumbnailSidebar({required this.document, required this.pageCount, required this.viewer, super.key});

  static const double width = 176;
  static const double itemExtent = 200;

  final PdfDocument document;
  final int pageCount;
  final ViewerState viewer;

  @override
  State<ThumbnailSidebar> createState() => _ThumbnailSidebarState();
}

class _ThumbnailSidebarState extends State<ThumbnailSidebar> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.viewer.currentPage.addListener(_revealCurrentPage);
  }

  @override
  void didUpdateWidget(covariant ThumbnailSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewer != widget.viewer) {
      oldWidget.viewer.currentPage.removeListener(_revealCurrentPage);
      widget.viewer.currentPage.addListener(_revealCurrentPage);
    }
  }

  @override
  void dispose() {
    widget.viewer.currentPage.removeListener(_revealCurrentPage);
    _scroll.dispose();
    super.dispose();
  }

  /// Görüntüleyicide sayfa değişince, küçük resmi görünür alana kaydır.
  void _revealCurrentPage() {
    final page = widget.viewer.currentPage.value;
    if (page == null || !_scroll.hasClients) return;
    final position = _scroll.position;
    final itemTop = (page - 1) * ThumbnailSidebar.itemExtent;
    final itemBottom = itemTop + ThumbnailSidebar.itemExtent;
    final viewTop = position.pixels;
    final viewBottom = viewTop + position.viewportDimension;
    if (itemTop >= viewTop && itemBottom <= viewBottom) return;

    final target = (itemTop - (position.viewportDimension - ThumbnailSidebar.itemExtent) / 2).clamp(
      0.0,
      position.maxScrollExtent,
    );
    _scroll.animateTo(target, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: ThumbnailSidebar.width,
      child: ValueListenableBuilder<int?>(
        valueListenable: widget.viewer.currentPage,
        builder: (context, currentPage, _) => ListView.builder(
          controller: _scroll,
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
          itemExtent: ThumbnailSidebar.itemExtent,
          itemCount: widget.pageCount,
          itemBuilder: (context, index) => PageThumbnail(
            document: widget.document,
            pageNumber: index + 1,
            selected: currentPage == index + 1,
            onTap: () => widget.viewer.goToPage(index + 1),
          ),
        ),
      ),
    );
  }
}
