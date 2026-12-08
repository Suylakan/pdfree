import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../l10n/app_localizations.dart';
import '../../document/application/document_controller.dart';
import '../../document/domain/edit_session.dart';
import '../../document/presentation/widgets/page_thumbnail.dart';

/// Sayfa düzenleyici: ızgara görünümünde sayfaları seç, sürükleyerek sırala,
/// döndür, sil; başka PDF ekle (birleştir) veya seçili sayfaları ayrı PDF yap.
///
/// Tüm işlemler anında görünür ve geri alınabilir; asıl PDF kaydederken üretilir.
class PageOrganizer extends ConsumerStatefulWidget {
  const PageOrganizer({
    required this.document,
    required this.onInsertPdf,
    required this.onExtract,
    required this.onDone,
    super.key,
  });

  /// Birleşik görünüm belgesi (küçük resimler bundan çizilir).
  final PdfDocument document;

  /// "PDF ekle": seçimin sonrasına (seçim yoksa sona) eklenir.
  final void Function(int insertIndex) onInsertPdf;

  /// "Ayrı PDF olarak kaydet"
  final void Function(Set<String> pageIds) onExtract;
  final VoidCallback onDone;

  @override
  ConsumerState<PageOrganizer> createState() => _PageOrganizerState();
}

class _PageOrganizerState extends ConsumerState<PageOrganizer> {
  final Set<String> _selected = {};
  String? _anchorId; // Shift ile aralık seçimi için

  /// Sürükleme sırasında bırakılacak konum (göstergeyi çizmek için).
  int? _dropIndex;

  /// Klavye kısayolları (Delete, Ctrl+A, Esc) için odak.
  ///
  /// `autofocus` yetmez: düzenleyici ekranı aynı kapsamda zaten odak sahibi
  /// olduğundan Flutter autofocus isteğini yok sayar; bu yüzden açıkça istenir.
  final FocusNode _focus = FocusNode(debugLabel: 'PageOrganizer');

  DocumentController get _controller => ref.read(documentControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _selectAll(EditSession session) => setState(() => _selected.addAll(session.pages.map((p) => p.id)));

  /// Esc: önce seçimi temizler; seçim yoksa düzenleyiciden çıkar.
  void _escape() {
    if (_selected.isEmpty) {
      widget.onDone();
    } else {
      setState(_selected.clear);
    }
  }

  void _onTap(EditSession session, String pageId) {
    final keys = HardwareKeyboard.instance;
    setState(() {
      if (keys.isShiftPressed && _anchorId != null) {
        final a = session.indexOfPage(_anchorId!);
        final b = session.indexOfPage(pageId);
        if (a >= 0 && b >= 0) {
          final (from, to) = a < b ? (a, b) : (b, a);
          _selected.addAll(session.pages.sublist(from, to + 1).map((p) => p.id));
          return;
        }
      }
      if (keys.isControlPressed || keys.isMetaPressed || _selected.isNotEmpty && !_isDesktopClick) {
        // Ctrl/⌘ ile (veya dokunmatikte seçim modundayken) tek tek ekle/çıkar
        _selected.contains(pageId) ? _selected.remove(pageId) : _selected.add(pageId);
      } else {
        _selected
          ..clear()
          ..add(pageId);
      }
      _anchorId = pageId;
    });
  }

  bool _isDesktopClick = true;

  void _rotate(int turns) => _controller.rotatePages(_selected, turns);

  void _delete(EditSession session) {
    if (_selected.length >= session.pageCount) {
      _snack(AppLocalizations.of(context).pagesCannotDeleteAll);
      return;
    }
    _controller.deletePages(_selected);
    setState(_selected.clear);
  }

  void _snack(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));

  /// Sürüklenen sayfayı (seçiliyse tüm seçimi) [targetIndex] konumuna taşı.
  void _drop(String draggedId, int targetIndex) {
    final ids = _selected.contains(draggedId) ? {..._selected} : {draggedId};
    _controller.movePages(ids, targetIndex);
    setState(() => _dropIndex = null);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(editSessionProvider);
    if (session == null) return const SizedBox.shrink();
    // Silinen sayfalar seçimden düşsün.
    _selected.removeWhere((id) => session.indexOfPage(id) < 0);
    final hasSelection = _selected.isNotEmpty;
    final insertIndex = hasSelection
        ? _selected.map(session.indexOfPage).reduce((a, b) => a > b ? a : b) + 1
        : session.pageCount;

    void deleteSelected() {
      if (hasSelection) _delete(session);
    }

    return CallbackShortcuts(
      bindings: {
        // macOS'ta "delete" tuşu Backspace gönderir.
        const SingleActivator(LogicalKeyboardKey.delete): deleteSelected,
        const SingleActivator(LogicalKeyboardKey.backspace): deleteSelected,
        const SingleActivator(LogicalKeyboardKey.keyA, control: true): () => _selectAll(session),
        const SingleActivator(LogicalKeyboardKey.keyA, meta: true): () => _selectAll(session),
        const SingleActivator(LogicalKeyboardKey.escape): _escape,
      },
      child: Focus(
        focusNode: _focus,
        child: Column(
          children: [
            _OrganizerToolbar(
              selectedCount: _selected.length,
              onSelectAll: () => _selectAll(session),
              onClearSelection: () => setState(_selected.clear),
              onRotateLeft: hasSelection ? () => _rotate(-1) : null,
              onRotateRight: hasSelection ? () => _rotate(1) : null,
              onDelete: hasSelection ? () => _delete(session) : null,
              onExtract: hasSelection ? () => widget.onExtract({..._selected}) : null,
              onInsertPdf: () => widget.onInsertPdf(insertIndex),
              onDone: widget.onDone,
            ),
            const Divider(height: 1),
            Expanded(
              child: Listener(
                onPointerDown: (e) {
                  // Dokunmatikte çoklu seçim için "seçim modu" davranışı
                  _isDesktopClick = e.kind == PointerDeviceKind.mouse;
                  // Odak başka yere kaçtıysa tıklayınca kısayollar yeniden çalışsın.
                  if (!_focus.hasFocus) _focus.requestFocus();
                },
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = (constraints.maxWidth / 170).floor().clamp(2, 12);
                    return GridView.builder(
                      padding: const EdgeInsets.all(16),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        childAspectRatio: 0.72,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                      ),
                      itemCount: session.pageCount,
                      itemBuilder: (context, index) {
                        final page = session.pages[index];
                        return _DraggablePage(
                          key: ValueKey(page.id),
                          pageId: page.id,
                          index: index,
                          dragCount: _selected.contains(page.id) ? _selected.length : 1,
                          showDropBefore: _dropIndex == index,
                          showDropAfter: _dropIndex == index + 1 && index == session.pageCount - 1,
                          onHover: (target) {
                            if (_dropIndex != target) setState(() => _dropIndex = target);
                          },
                          onDrop: _drop,
                          child: PageThumbnail(
                            document: widget.document,
                            pageNumber: index + 1,
                            selected: _selected.contains(page.id),
                            onTap: () => _onTap(session, page.id),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sürüklenebilir ve üzerine bırakılabilir sayfa hücresi.
class _DraggablePage extends StatelessWidget {
  const _DraggablePage({
    required this.pageId,
    required this.index,
    required this.dragCount,
    required this.showDropBefore,
    required this.showDropAfter,
    required this.onHover,
    required this.onDrop,
    required this.child,
    super.key,
  });

  final String pageId;
  final int index;
  final int dragCount;
  final bool showDropBefore;
  final bool showDropAfter;
  final ValueChanged<int?> onHover;
  final void Function(String draggedId, int targetIndex) onDrop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        // İmlecin (parmağın) hücredeki yerine göre: sol yarı → önüne, sağ yarı → arkasına.
        // Sürüklemeler `pointerDragAnchorStrategy` kullandığı için `details.offset`
        // doğrudan imlecin küresel konumudur (sayfanın nereden tutulduğundan bağımsız).
        int targetFor(Offset pointer) {
          final box = context.findRenderObject() as RenderBox?;
          if (box == null || !box.hasSize) return index;
          final local = box.globalToLocal(pointer);
          return local.dx < box.size.width / 2 ? index : index + 1;
        }

        final feedbackSize = Size(constraints.maxWidth * 0.8, constraints.maxHeight * 0.8);
        // Önizleme imlecin altında ortalanır (sol-üst köşesi imleçte olmasın).
        final feedback = Transform.translate(
          offset: Offset(-feedbackSize.width / 2, -feedbackSize.height / 2),
          child: Material(
            color: Colors.transparent,
            child: Badge(
              isLabelVisible: dragCount > 1,
              label: Text('$dragCount'),
              child: SizedBox.fromSize(
                size: feedbackSize,
                child: Opacity(opacity: 0.85, child: child),
              ),
            ),
          ),
        );

        // Dokunmatikte uzun basınca sürüklenir (kaydırmayla çakışmasın); farede hemen.
        final isTouchPlatform =
            defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
        final draggable = isTouchPlatform
            ? LongPressDraggable<String>(
                data: pageId,
                dragAnchorStrategy: pointerDragAnchorStrategy,
                feedback: feedback,
                childWhenDragging: Opacity(opacity: 0.35, child: child),
                onDragEnd: (_) => onHover(null),
                child: child,
              )
            : Draggable<String>(
                data: pageId,
                dragAnchorStrategy: pointerDragAnchorStrategy,
                feedback: feedback,
                childWhenDragging: Opacity(opacity: 0.35, child: child),
                onDragEnd: (_) => onHover(null),
                child: child,
              );

        return DragTarget<String>(
          onMove: (details) => onHover(targetFor(details.offset)),
          onLeave: (_) {},
          onAcceptWithDetails: (details) => onDrop(details.data, targetFor(details.offset)),
          builder: (context, candidates, rejected) => Stack(
            children: [
              Positioned.fill(child: draggable),
              // Bırakma konumu göstergesi
              if (showDropBefore) _dropBar(scheme, left: true),
              if (showDropAfter) _dropBar(scheme, left: false),
            ],
          ),
        );
      },
    );
  }

  Widget _dropBar(ColorScheme scheme, {required bool left}) => Positioned(
    top: 8,
    bottom: 24,
    left: left ? -5 : null,
    right: left ? null : -5,
    child: Container(
      width: 4,
      decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(2)),
    ),
  );
}

class _OrganizerToolbar extends StatelessWidget {
  const _OrganizerToolbar({
    required this.selectedCount,
    required this.onSelectAll,
    required this.onClearSelection,
    required this.onRotateLeft,
    required this.onRotateRight,
    required this.onDelete,
    required this.onExtract,
    required this.onInsertPdf,
    required this.onDone,
  });

  final int selectedCount;
  final VoidCallback onSelectAll;
  final VoidCallback onClearSelection;
  final VoidCallback? onRotateLeft;
  final VoidCallback? onRotateRight;
  final VoidCallback? onDelete;
  final VoidCallback? onExtract;
  final VoidCallback onInsertPdf;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: [
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                selectedCount == 0 ? l10n.pagesDragHint : l10n.pagesSelected(selectedCount),
                style: theme.textTheme.titleSmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              tooltip: selectedCount == 0 ? l10n.pagesSelectAll : l10n.pagesClearSelection,
              icon: Icon(selectedCount == 0 ? Icons.select_all : Icons.deselect),
              onPressed: selectedCount == 0 ? onSelectAll : onClearSelection,
            ),
            IconButton(tooltip: l10n.pagesRotateLeft, icon: const Icon(Icons.rotate_left), onPressed: onRotateLeft),
            IconButton(tooltip: l10n.pagesRotateRight, icon: const Icon(Icons.rotate_right), onPressed: onRotateRight),
            IconButton(tooltip: l10n.pagesDelete, icon: const Icon(Icons.delete_outline), onPressed: onDelete),
            IconButton(tooltip: l10n.pagesExtract, icon: const Icon(Icons.file_copy_outlined), onPressed: onExtract),
            IconButton(tooltip: l10n.pagesInsertPdf, icon: const Icon(Icons.note_add_outlined), onPressed: onInsertPdf),
            const SizedBox(width: 8),
            FilledButton(onPressed: onDone, child: Text(l10n.actionDone)),
          ],
        ),
      ),
    );
  }
}
