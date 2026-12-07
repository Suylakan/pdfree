import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/pdf/models/page_geometry.dart';
import '../../../core/pdf/models/page_overlay.dart';
import '../../../core/utils/ids.dart';
import '../../../l10n/app_localizations.dart';
import '../../document/application/document_controller.dart';
import '../../document/application/export_plan_builder.dart';
import '../../document/domain/page_ref.dart';
import '../application/editor_tools.dart';
import '../application/text_snapping.dart';
import 'annotation_dialogs.dart';
import 'overlay_image_cache.dart';
import 'overlay_painter.dart';

/// Bir sayfanın üstündeki etkileşimli katman: içerikleri çizer, etkin araca göre
/// çizim / işaretleme / yerleştirme yapar, seçili içeriği taşıtır ve boyutlandırır.
///
/// pdfrx bu widget'ı sayfanın üstüne, yakınlaştırma dönüşümünün İÇİNE koyar;
/// bu yüzden koordinatlar yakınlaştırmadan bağımsızdır.
class PageOverlayLayer extends ConsumerStatefulWidget {
  const PageOverlayLayer({required this.page, required this.pageIndex, required this.size, super.key});

  /// Görünüm belgesindeki sayfa (toplam dönüş bilgisini taşır).
  final PdfPage page;
  /// Sayfanın oturumdaki sırası (içerikler oturumdan canlı okunur).
  final int pageIndex;
  final Size size;

  @override
  ConsumerState<PageOverlayLayer> createState() => _PageOverlayLayerState();
}

class _PageOverlayLayerState extends ConsumerState<PageOverlayLayer> {
  /// Sürmekte olan çizim / işaretleme (önizleme).
  PageOverlay? _draft;
  final List<Offset> _inkPoints = [];
  Offset? _dragStart;

  /// Sayfa metninin karakter dikdörtgenleri (işaretleme için; ilk kullanımda yüklenir).
  List<Rect>? _charRects;
  bool _loadingText = false;

  /// Bu sayfanın güncel referansı (her build'de oturumdan alınır).
  late PageRef _pageRef;

  PageGeometry get _geometry {
    final turns = widget.page.rotation.index;
    return PageGeometry(
      unrotatedSize: PageGeometry.unrotate(Size(widget.page.width, widget.page.height), turns),
      quarterTurns: turns,
      viewRect: Offset.zero & widget.size,
    );
  }

  DocumentController get _controller => ref.read(documentControllerProvider.notifier);

  @override
  Widget build(BuildContext context) {
    final tool = ref.watch(editorToolProvider);
    final selection = ref.watch(overlaySelectionProvider);
    final session = ref.watch(editSessionProvider);
    if (session == null || widget.pageIndex >= session.pageCount) return const SizedBox.shrink();
    _pageRef = session.pages[widget.pageIndex];
    final imageCache = ref.watch(overlayImageCacheProvider);
    final geometry = _geometry;
    final scheme = Theme.of(context).colorScheme;
    final overlays = _pageRef.overlays;
    final selectedId = selection?.pageId == _pageRef.id ? selection!.overlayId : null;

    if (tool.isMarkup && _charRects == null) _ensureText();

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: OverlayPainter(
                overlays: overlays,
                geometry: geometry,
                images: session.images,
                imageCache: imageCache,
                draft: _draft,
                selectedId: selectedId,
                selectionColor: scheme.primary,
              ),
            ),
          ),
        ),

        // Notlar: dokunulabilir simgeler
        for (final note in overlays.whereType<NoteOverlay>()) _noteIcon(note, geometry, selectedId == note.id, tool),

        // Çizim / işaretleme: tüm sayfa sürüklemeyi yakalar
        if (tool.capturesDrag)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (d) => _onDrawStart(tool, d.localPosition),
              onPanUpdate: (d) => _onDrawUpdate(tool, d.localPosition),
              onPanEnd: (_) => _onDrawEnd(tool),
              onPanCancel: () => setState(() => _draft = null),
              child: const MouseRegion(cursor: SystemMouseCursors.precise),
            ),
          ),

        // Not / metin: dokununca yerleştir
        if (tool.placesOnTap)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _placeOnTap(tool, d.localPosition),
              child: const MouseRegion(cursor: SystemMouseCursors.cell),
            ),
          ),

        // Seç modu: içerikleri seç, taşı, boyutlandır
        if (tool == EditorTool.select)
          for (final overlay in overlays.where((o) => o is! NoteOverlay))
            _selectableRegion(overlay, geometry, selectedId == overlay.id),
      ],
    );
  }

  // ------------------------------------------------------------------ Çizim ve işaretleme

  Future<void> _ensureText() async {
    if (_loadingText) return;
    _loadingText = true;
    try {
      final text = await widget.page.loadStructuredText(ensureLoaded: true);
      final h = _geometry.unrotatedSize.height;
      // PDF koordinatı (sol-alt orijin) → sayfa koordinatı (sol-üst orijin)
      final rects = [for (final r in text.charRects) Rect.fromLTRB(r.left, h - r.top, r.right, h - r.bottom)];
      if (mounted) setState(() => _charRects = rects);
    } catch (_) {
      if (mounted) setState(() => _charRects = const []);
    }
  }

  void _onDrawStart(EditorTool tool, Offset viewPoint) {
    final p = _geometry.toPage(viewPoint);
    _dragStart = p;
    _inkPoints
      ..clear()
      ..add(p);
    _updateDraft(tool, p);
  }

  void _onDrawUpdate(EditorTool tool, Offset viewPoint) {
    final p = _geometry.toPage(viewPoint);
    if (tool == EditorTool.ink) {
      // Çok yakın noktaları atla: daha az veri, daha pürüzsüz çizgi.
      if ((p - _inkPoints.last).distance < 0.6) return;
      _inkPoints.add(p);
    }
    _updateDraft(tool, p);
  }

  void _updateDraft(EditorTool tool, Offset current) {
    final settings = ref.read(toolSettingsProvider);
    setState(() {
      if (tool == EditorTool.ink) {
        _draft = InkOverlay(
          id: 'draft',
          strokes: [List.of(_inkPoints)],
          color: settings.inkColor,
          width: settings.inkWidth,
        );
      } else if (tool.isMarkup && _dragStart != null) {
        final rects = markupRectsForDrag(_charRects ?? const [], _dragStart!, current);
        _draft = MarkupOverlay(id: 'draft', kind: _kindOf(tool), rects: rects, color: settings.colorFor(tool));
      }
    });
  }

  void _onDrawEnd(EditorTool tool) {
    final draft = _draft;
    setState(() => _draft = null);
    _dragStart = null;
    if (draft == null) return;
    final id = newId('o');
    final overlay = switch (draft) {
      InkOverlay() => InkOverlay(id: id, strokes: draft.strokes, color: draft.color, width: draft.width),
      MarkupOverlay() when draft.rects.every((r) => r.width > 1 && r.height > 1) => MarkupOverlay(
        id: id,
        kind: draft.kind,
        rects: draft.rects,
        color: draft.color,
      ),
      _ => null,
    };
    if (overlay != null) _controller.upsertOverlay(_pageRef.id, overlay);
  }

  static MarkupKind _kindOf(EditorTool tool) => switch (tool) {
    EditorTool.underline => MarkupKind.underline,
    EditorTool.strikeout => MarkupKind.strikeout,
    _ => MarkupKind.highlight,
  };

  // ------------------------------------------------------------------ Not ve metin

  Future<void> _placeOnTap(EditorTool tool, Offset viewPoint) async {
    final settings = ref.read(toolSettingsProvider);
    final geometry = _geometry;
    final pageId = _pageRef.id;
    if (tool == EditorTool.note) {
      final text = await showNoteDialog(context);
      if (text == null || text.isEmpty || !mounted) return;
      final s = NoteOverlay.iconSize;
      final anchor = geometry.toPage(viewPoint) - Offset(s / 2, s / 2);
      final note = NoteOverlay(id: newId('o'), anchor: anchor, text: text, color: settings.noteColor);
      _controller.upsertOverlay(pageId, note);
    } else if (tool == EditorTool.text) {
      final input = await showTextBoxDialog(context, fontSize: settings.fontSize, color: settings.textColor);
      if (input == null || !mounted) return;
      final turns = geometry.quarterTurns;
      // Kutu, ekranda dokunulan noktadan sağa-aşağı açılır; içerik o anki görünümde dik durur.
      final draftBox = TextBoxOverlay(
        id: newId('o'),
        rect: Rect.zero,
        quarterTurns: turns,
        text: input.text,
        fontSize: input.fontSize,
        color: input.color,
      );
      final width = (geometry.rotatedSize.width * 0.45).clamp(80.0, 320.0);
      final painter = layoutTextBox(draftBox, width);
      final contentSize = Size(width, painter.height + 2);
      painter.dispose();
      final viewRect = Rect.fromLTWH(
        viewPoint.dx,
        viewPoint.dy,
        contentSize.width * geometry.scale,
        contentSize.height * geometry.scale,
      );
      final box = draftBox.withRect(geometry.rectToPage(viewRect));
      _controller.upsertOverlay(pageId, box);
      ref.read(overlaySelectionProvider.notifier).select(pageId, box.id);
    }
    // İçerik ekledikten sonra seç moduna dön (yanlışlıkla ikinci kez eklemeyi önler).
    ref.read(editorToolProvider.notifier).select(EditorTool.select);
    ref.read(toolSettingsProvider.notifier).update((s) => s);
  }

  Widget _noteIcon(NoteOverlay note, PageGeometry geometry, bool selected, EditorTool tool) {
    final rect = geometry.rectToView(note.bounds);
    return Positioned.fromRect(
      rect: rect,
      child: Tooltip(
        message: note.text,
        child: GestureDetector(
          onTap: () async {
            if (tool != EditorTool.select) return;
            ref.read(overlaySelectionProvider.notifier).select(_pageRef.id, note.id);
            final text = await showNoteDialog(context, initial: note.text);
            if (text == null || !mounted) return;
            if (text.isEmpty) {
              _controller.removeOverlay(_pageRef.id, note.id);
            } else {
              _controller.upsertOverlay(_pageRef.id, note.withText(text));
            }
          },
          onPanStart: tool == EditorTool.select ? (_) => _controller.beginTransientEdit() : null,
          onPanUpdate: tool == EditorTool.select
              ? (d) => _controller.updateTransient((s) {
                  final current = s.pageById(_pageRef.id)?.overlays.where((o) => o.id == note.id).firstOrNull;
                  if (current == null) return s;
                  return s.upsertOverlay(_pageRef.id, current.translate(geometry.deltaToPage(d.delta)));
                })
              : null,
          onPanEnd: tool == EditorTool.select ? (_) => _controller.endTransientEdit() : null,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color(note.color),
              borderRadius: BorderRadius.circular(rect.width * 0.2),
              border: selected ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2) : null,
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 2, offset: Offset(0, 1))],
            ),
            child: FittedBox(child: Icon(Icons.sticky_note_2_outlined, color: Colors.black.withValues(alpha: 0.75))),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ Seç, taşı, boyutlandır

  Widget _selectableRegion(PageOverlay overlay, PageGeometry geometry, bool selected) {
    final pageId = _pageRef.id;
    final rect = geometry.rectToView(overlay.bounds).inflate(4);
    final selection = ref.read(overlaySelectionProvider.notifier);
    final l10n = AppLocalizations.of(context);

    Widget region = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => selection.select(pageId, overlay.id),
      onDoubleTap: overlay is TextBoxOverlay ? () => _editText(overlay) : null,
      onPanStart: selected ? (_) => _controller.beginTransientEdit() : null,
      onPanUpdate: selected
          ? (d) => _controller.updateTransient((s) {
              final current = s.pageById(pageId)?.overlays.where((o) => o.id == overlay.id).firstOrNull;
              if (current == null) return s;
              return s.upsertOverlay(pageId, current.translate(geometry.deltaToPage(d.delta)));
            })
          : null,
      onPanEnd: selected ? (_) => _controller.endTransientEdit() : null,
      child: MouseRegion(cursor: selected ? SystemMouseCursors.move : SystemMouseCursors.click),
    );

    return Positioned.fromRect(
      rect: rect,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(child: region),
          if (selected) ...[
            // Sil düğmesi (sağ üst)
            Positioned(
              right: -14,
              top: -14,
              child: _HandleButton(
                icon: Icons.close,
                tooltip: l10n.overlayDelete,
                onTap: () {
                  selection.clear();
                  _controller.removeOverlay(pageId, overlay.id);
                },
              ),
            ),
            // Metin düzenle (sol üst)
            if (overlay is TextBoxOverlay)
              Positioned(
                left: -14,
                top: -14,
                child: _HandleButton(icon: Icons.edit, tooltip: l10n.actionEdit, onTap: () => _editText(overlay)),
              ),
            // Boyutlandırma tutamacı (sağ alt)
            if (overlay is BoxOverlay)
              Positioned(
                right: -10,
                bottom: -10,
                child: _ResizeHandle(
                  onStart: _controller.beginTransientEdit,
                  onEnd: _controller.endTransientEdit,
                  onDrag: (delta) => _controller.updateTransient((s) {
                    final current = s.pageById(pageId)?.overlays.whereType<BoxOverlay>().where((o) => o.id == overlay.id).firstOrNull;
                    if (current == null) return s;
                    return s.upsertOverlay(pageId, _resized(current, geometry, delta));
                  }),
                ),
              ),
          ],
        ],
      ),
    );
  }

  /// Kutuyu ekranda sağ-alt köşeden boyutlandırır; resim ve imzada en-boy oranı korunur.
  BoxOverlay _resized(BoxOverlay box, PageGeometry geometry, Offset delta) {
    final view = geometry.rectToView(box.rect);
    var width = (view.width + delta.dx).clamp(16.0, double.infinity);
    var height = (view.height + delta.dy).clamp(12.0, double.infinity);
    if (box is! TextBoxOverlay) {
      final aspect = view.width / view.height;
      if ((delta.dx / view.width).abs() >= (delta.dy / view.height).abs()) {
        height = width / aspect;
      } else {
        width = height * aspect;
      }
    }
    return box.withRect(geometry.rectToPage(Rect.fromLTWH(view.left, view.top, width, height)));
  }

  Future<void> _editText(TextBoxOverlay box) async {
    final input = await showTextBoxDialog(context, initial: box.text, fontSize: box.fontSize, color: box.color);
    if (input == null || !mounted) return;
    var updated = box.copyWith(text: input.text, fontSize: input.fontSize, color: input.color);
    // Yazı büyüdüyse kutuyu metne göre uzat (genişlik korunur).
    final map = BoxMapping(updated.rect, updated.quarterTurns);
    final painter = layoutTextBox(updated, map.contentSize.width);
    final needed = painter.height + 2;
    painter.dispose();
    if (needed > map.contentSize.height) {
      final g = _geometry;
      final view = g.rectToView(updated.rect);
      final grow = (needed - map.contentSize.height) * g.scale;
      final contentVertical = (g.quarterTurns - updated.quarterTurns).isEven;
      final grown = contentVertical
          ? Rect.fromLTWH(view.left, view.top, view.width, view.height + grow)
          : Rect.fromLTWH(view.left, view.top, view.width + grow, view.height);
      updated = updated.withRect(g.rectToPage(grown));
    }
    _controller.upsertOverlay(_pageRef.id, updated);
  }
}

class _HandleButton extends StatelessWidget {
  const _HandleButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: scheme.primary,
        shape: const CircleBorder(),
        elevation: 2,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(4), child: Icon(icon, size: 16, color: scheme.onPrimary)),
        ),
      ),
    );
  }
}

class _ResizeHandle extends StatelessWidget {
  const _ResizeHandle({required this.onStart, required this.onDrag, required this.onEnd});

  final VoidCallback onStart;
  final ValueChanged<Offset> onDrag;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeDownRight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => onStart(),
        onPanUpdate: (d) => onDrag(d.delta),
        onPanEnd: (_) => onEnd(),
        child: Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: scheme.surface,
            shape: BoxShape.circle,
            border: Border.all(color: scheme.primary, width: 3),
          ),
        ),
      ),
    );
  }
}
