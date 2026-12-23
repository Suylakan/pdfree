import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/pdf/models/glyph_directions.dart';
import '../../../core/pdf/models/page_geometry.dart';
import '../../../core/pdf/models/page_overlay.dart';
import '../../../core/pdf/pdfrx/page_text_rects.dart';
import '../../../core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import '../../../core/utils/ids.dart';
import '../../../l10n/app_localizations.dart';
import '../../document/application/document_controller.dart';
import '../../document/application/export_plan_builder.dart';
import '../../document/domain/page_ref.dart';
import '../../edit_text/presentation/text_edit_layer.dart';
import '../application/editor_tools.dart';
import '../application/text_snapping.dart';
import 'annotation_dialogs.dart';
import 'overlay_image_cache.dart';
import 'overlay_painter.dart';

/// Sayfa metni önbelleğinin anahtarı: hangi kaynağın kaçıncı sayfası.
typedef _TextKey = ({String sourceId, int sourceIndex});

/// Sürükleme tanıyıcılarının (çizim, taşıma, boyutlandırma) kabul ettiği aygıtlar.
/// İzleme dörtgeninin iki parmak hareketi bilerek yok: o, görüntüleyiciye iletilir
/// (kaydırma / yakınlaştırma); içerik taşımamalı, çizgi çizmemeli.
const _dragDevices = {
  PointerDeviceKind.touch,
  PointerDeviceKind.mouse,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
  PointerDeviceKind.unknown,
};

/// Bir sayfanın üstündeki etkileşimli katman: içerikleri çizer, etkin araca göre
/// çizim / işaretleme / yerleştirme yapar, seçili içeriği taşıtır ve boyutlandırır.
///
/// pdfrx bu widget'ı sayfanın ekrandaki dikdörtgenine, görüntüleyicinin hareket
/// algılayıcısıyla AYNI yığına kardeş olarak koyar: katmanın isabet aldığı yerde
/// görüntüleyici olayı hiç görmez. Bu yüzden:
/// - tekerlek, izleme dörtgeni ve (çizim araçlarında) iki parmak hareketi
///   [viewerController]'a iletilir;
/// - not/metin yerleştirme ve seçili olmayan içerikler isabeti görüntüleyiciyle
///   paylaşır (üstlerinden de kaydırılır, yakınlaştırılır).
class PageOverlayLayer extends ConsumerStatefulWidget {
  const PageOverlayLayer({
    required this.page,
    required this.pageIndex,
    required this.size,
    this.viewerController,
    super.key,
  });

  /// Görünüm belgesindeki sayfa (toplam dönüş bilgisini taşır).
  final PdfPage page;
  /// Sayfanın oturumdaki sırası (içerikler oturumdan canlı okunur).
  final int pageIndex;
  final Size size;

  /// Katmanın yuttuğu kaydırma / yakınlaştırma hareketlerinin iletileceği görüntüleyici.
  final PdfViewerController? viewerController;

  @override
  ConsumerState<PageOverlayLayer> createState() => _PageOverlayLayerState();
}

class _PageOverlayLayerState extends ConsumerState<PageOverlayLayer> {
  /// Sürmekte olan çizim / işaretleme (önizleme).
  PageOverlay? _draft;
  final List<Offset> _inkPoints = [];
  Offset? _dragStart;

  /// Sayfa metninin karakterleri (işaretleme için; ilk kullanımda yüklenir).
  List<MarkupChar>? _chars;

  /// [_chars]'in ait olduğu kaynak sayfa. pdfrx bu katmanı sayfa NUMARASINA göre
  /// yeniden kullanır; yuvaya başka sayfa gelince (silme, taşıma, geri al, başka belge)
  /// önbellek geçersizdir.
  _TextKey? _textKey;

  /// Metni yüklenmekte olan kaynak sayfa (aynısı için ikinci yükleme başlatılmaz).
  _TextKey? _textLoading;

  /// Katmana basılı dokunmatik parmaklar (genel konum).
  final Map<int, Offset> _touches = {};

  /// Çizim sırasında ikinci parmak değdi: bu hareket çizim değil, yakınlaştırmadır.
  bool _drawSuppressed = false;

  /// Görüntüleyiciye iletilen iki parmak hareketi.
  ({Offset origin, double span, Offset lastPan})? _pinch;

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
  void dispose() {
    // Katman iki parmak hareketinin ortasında kalktı: görüntüleyicideki hareketi kapat.
    final pinch = _pinch;
    final viewer = widget.viewerController;
    if (pinch != null && viewer != null) {
      _pinch = null;
      // Yaşam döngüsü içinde başka widget'ın durumu değiştirilmez; bir sonraki mikro görevde.
      scheduleMicrotask(() {
        if (viewer.isReady) {
          viewer.handlePointerPanZoomEvent(PointerPanZoomEndEvent(position: pinch.origin + pinch.lastPan));
        }
      });
    }
    super.dispose();
  }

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

    // Yuvadaki sayfa değiştiyse eski sayfanın metni kullanılmaz.
    final textKey = (sourceId: _pageRef.sourceId, sourceIndex: _pageRef.sourceIndex);
    if (textKey != _textKey) {
      _textKey = textKey;
      _chars = null;
    }
    if (tool.isMarkup && _chars == null) _ensureText(textKey);

    // Araç değiştiyse yarım kalan çizim önizlemesi ekranda kalmasın.
    if (!tool.capturesDrag && _draft != null) {
      _draft = null;
      _dragStart = null;
    }

    final selected = tool == EditorTool.select && selectedId != null
        ? overlays.where((o) => o.id == selectedId && o is! NoteOverlay).firstOrNull
        : null;

    return Listener(
      onPointerSignal: _forwardPointerSignal,
      onPointerPanZoomStart: _forwardPanZoom,
      onPointerPanZoomUpdate: _forwardPanZoom,
      onPointerPanZoomEnd: _forwardPanZoom,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerEnd,
      onPointerCancel: _onPointerEnd,
      child: Stack(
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
                supportedDevices: _dragDevices,
                onPanStart: (d) => _onDrawStart(tool, d.localPosition),
                onPanUpdate: (d) => _onDrawUpdate(tool, d.localPosition),
                onPanEnd: (_) => _onDrawEnd(tool),
                onPanCancel: _cancelDraw,
                child: const MouseRegion(cursor: SystemMouseCursors.precise),
              ),
            ),

          // Not / metin: dokununca yerleştir. Yarı saydam: sürükleme ve iki parmak
          // görüntüleyiciye de ulaşır (sayfa bu modda da kaydırılır / yakınlaştırılır).
          if (tool.placesOnTap)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTapUp: (d) => _placeOnTap(tool, d.localPosition),
                child: const MouseRegion(opaque: false, cursor: SystemMouseCursors.cell),
              ),
            ),

          // Metni düzenle: satıra dokununca yerinde düzenleyici
          if (tool == EditorTool.editText)
            Positioned.fill(child: TextEditLayer(
                page: widget.page,
                pageRef: _pageRef,
                geometry: geometry,
                viewerController: widget.viewerController,
              )),

          // Seç modu: içerikleri seç, taşı, boyutlandır
          if (tool == EditorTool.select) ...[
            for (final overlay in overlays.where((o) => o is! NoteOverlay && o is! OcrTextOverlay && o is! TextEditOverlay))
              _selectableRegion(overlay, geometry, selectedId == overlay.id),
            // Tutamaçlar en üstte: başka bir içeriğin bölgesi onları örtmesin.
            if (selected != null) ..._selectionHandles(selected, geometry),
          ],
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ Görüntüleyiciye iletme

  /// Katman isabet aldığında görüntüleyicinin tekerlek dinleyicisi olayı görmez;
  /// tekerleği (Ctrl+tekerlek yakınlaştırma dahil) çözümleyici üzerinden ona ilet.
  void _forwardPointerSignal(PointerSignalEvent event) {
    final viewer = widget.viewerController;
    if (event is! PointerScrollEvent || viewer == null || !viewer.isReady) return;
    GestureBinding.instance.pointerSignalResolver.register(event, viewer.handlePointerSignalEvent);
  }

  /// İzleme dörtgeniyle kaydırma / yakınlaştırma (sürükleme tanıyıcılarımız bunu almaz).
  void _forwardPanZoom(PointerEvent event) {
    final viewer = widget.viewerController;
    if (viewer == null || !viewer.isReady) return;
    viewer.handlePointerPanZoomEvent(event);
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_touches.isEmpty) _drawSuppressed = false; // yeni hareket
    if (event.kind != PointerDeviceKind.touch) return;
    _touches[event.pointer] = event.position;
    // Çizim araçlarında ikinci parmak: çizgi değil, görüntüleyicide yakınlaştırma / kaydırma.
    // (Not/metin modunda gerek yok: orada görüntüleyici dokunuşu zaten kendisi alır.)
    if (_touches.length == 2 && ref.read(editorToolProvider).capturesDrag) {
      _drawSuppressed = true;
      _cancelDraw();
      _startPinch();
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_touches.containsKey(event.pointer)) return;
    _touches[event.pointer] = event.position;
    _updatePinch();
  }

  void _onPointerEnd(PointerEvent event) {
    if (_touches.remove(event.pointer) == null) return;
    _endPinch();
  }

  void _startPinch() {
    final viewer = widget.viewerController;
    if (viewer == null || !viewer.isReady) return;
    final [a, b] = _touches.values.take(2).toList();
    final focal = (a + b) / 2;
    _pinch = (origin: focal, span: (a - b).distance, lastPan: Offset.zero);
    viewer.handlePointerPanZoomEvent(PointerPanZoomStartEvent(position: focal));
  }

  void _updatePinch() {
    final pinch = _pinch;
    final viewer = widget.viewerController;
    if (pinch == null || viewer == null || !viewer.isReady || _touches.length < 2) return;
    final [a, b] = _touches.values.take(2).toList();
    // pdfrx toplam kaydırma ve ölçek bekler (hareketin başından beri).
    final pan = (a + b) / 2 - pinch.origin;
    final scale = pinch.span > 0 ? (a - b).distance / pinch.span : 1.0;
    viewer.handlePointerPanZoomEvent(
      PointerPanZoomUpdateEvent(position: pinch.origin, pan: pan, panDelta: pan - pinch.lastPan, scale: scale),
    );
    _pinch = (origin: pinch.origin, span: pinch.span, lastPan: pan);
  }

  void _endPinch() {
    final pinch = _pinch;
    _pinch = null;
    final viewer = widget.viewerController;
    if (pinch == null || viewer == null || !viewer.isReady) return;
    viewer.handlePointerPanZoomEvent(PointerPanZoomEndEvent(position: pinch.origin + pinch.lastPan));
  }

  // ------------------------------------------------------------------ Çizim ve işaretleme

  Future<void> _ensureText(_TextKey key) async {
    if (_textLoading == key) return;
    _textLoading = key;
    final chars = await _loadChars(
      ref.read(pdfrxEngineProvider).documentOf(key.sourceId),
      key.sourceIndex,
      () => ref.read(pdfEngineProvider).readGlyphDirections(key.sourceId, key.sourceIndex),
    );
    if (_textLoading == key) _textLoading = null;
    // Bu arada yuvaya başka sayfa geldiyse sonuç eskidir: at. (null: henüz yok, sonra yeniden denenir.)
    if (!mounted || _textKey != key || chars == null) return;
    setState(() => _chars = chars);
  }

  /// Kaynak sayfanın karakterlerini sayfa koordinatında (sol-üst orijin) yükler.
  ///
  /// Görünüm belgesindeki sayfa yerine KAYNAK sayfa kullanılır: görünüm sayfası henüz
  /// ölçülmemiş bir yer tutucu olabilir ve onun `ensureLoaded`'ı sayfayı görünümdeki
  /// sırasıyla kaynak belgede arar (yanlış sayfa). Metin döndürmeden bağımsızdır.
  static Future<List<MarkupChar>?> _loadChars(
    PdfDocument? document,
    int index,
    Future<GlyphDirections> Function() readDirections,
  ) async {
    if (document == null || index < 0 || index >= document.pages.length) return const [];
    try {
      var page = document.pages[index];
      if (!page.isLoaded) {
        // İlerlemeli yüklemede sayfa henüz ölçülmemiş olabilir: yalnızca bu sayfayı hemen ölçtür.
        try {
          await document.loadPageMetadata(pageNumbers: [index + 1]);
        } catch (_) {
          // Eşzamanlı yükleme sayfa listesini değiştirmiş olabilir; aşağıda arka plan yüklemesini bekleriz.
        }
        page = document.pages[index];
        if (!page.isLoaded) {
          final loaded = await page.waitForLoaded(timeout: const Duration(seconds: 10));
          if (loaded == null) return null;
          page = loaded;
        }
      }
      final text = await page.loadStructuredText();
      // Yönler okunamazsa metin yatay sayılır; işaretleme yine çalışır.
      final directions = await readDirections().catchError((_) => GlyphDirections.none);
      return directedCharsInPageSpace(text, page, directions);
    } catch (_) {
      return const []; // metin okunamadı: sürüklenen alanın kendisi işaretlenir
    }
  }

  void _onDrawStart(EditorTool tool, Offset viewPoint) {
    if (_drawSuppressed) return;
    final p = _geometry.toPage(viewPoint);
    _dragStart = p;
    _inkPoints
      ..clear()
      ..add(p);
    _updateDraft(tool, p);
  }

  void _onDrawUpdate(EditorTool tool, Offset viewPoint) {
    if (_drawSuppressed || _dragStart == null) return;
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
        final lines = markupLinesForDrag(
          _chars ?? const [],
          _dragStart!,
          current,
          viewTurns: _geometry.quarterTurns,
        );
        _draft = lines.isEmpty
            ? null
            : MarkupOverlay(id: 'draft', kind: _kindOf(tool), lines: lines, color: settings.colorFor(tool));
      }
    });
  }

  /// Önizlemeyi kaydetmeden bırakır.
  void _cancelDraw() {
    _dragStart = null;
    _inkPoints.clear();
    if (_draft != null) setState(() => _draft = null);
  }

  void _onDrawEnd(EditorTool tool) {
    final draft = _draft;
    _cancelDraw();
    if (draft == null || _drawSuppressed) return;
    final id = newId('o');
    final overlay = switch (draft) {
      InkOverlay() => InkOverlay(id: id, strokes: draft.strokes, color: draft.color, width: draft.width),
      MarkupOverlay() => MarkupOverlay(id: id, kind: draft.kind, lines: draft.lines, color: draft.color),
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
    final selectMode = tool == EditorTool.select;
    final pageId = _pageRef.id;
    return Positioned.fromRect(
      key: ValueKey('note:${note.id}'),
      rect: rect,
      // Seç modu dışında simge yalnızca görünür; dokunuş alttaki sayfaya / görüntüleyiciye geçer.
      child: IgnorePointer(
        ignoring: !selectMode,
        child: Tooltip(
          message: note.text,
          child: _TransientDrag(
            controller: _controller,
            enabled: selectMode,
            onTap: () async {
              if (!selectMode) return;
              ref.read(overlaySelectionProvider.notifier).select(pageId, note.id);
              final text = await showNoteDialog(context, initial: note.text);
              if (text == null || !mounted) return;
              if (text.isEmpty) {
                _controller.removeOverlay(pageId, note.id);
              } else {
                _controller.upsertOverlay(pageId, note.withText(text));
              }
            },
            onUpdate: (delta) => _controller.updateTransient((s) {
              final current = s.pageById(pageId)?.overlays.where((o) => o.id == note.id).firstOrNull;
              if (current == null) return s;
              return s.upsertOverlay(pageId, current.translate(geometry.deltaToPage(delta)));
            }),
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
      ),
    );
  }

  // ------------------------------------------------------------------ Seç, taşı, boyutlandır

  static Rect _regionRect(PageOverlay overlay, PageGeometry geometry) =>
      geometry.rectToView(overlay.bounds).inflate(4);

  Widget _selectableRegion(PageOverlay overlay, PageGeometry geometry, bool selected) {
    final pageId = _pageRef.id;
    return Positioned.fromRect(
      key: ValueKey('region:${overlay.id}'),
      rect: _regionRect(overlay, geometry),
      child: _TransientDrag(
        controller: _controller,
        enabled: selected,
        // Seçili içerik sürüklemeyi sahiplenir. Seçili olmayan yalnızca dokunmayı yakalar ve
        // isabeti görüntüleyiciyle paylaşır: vurgulu bir paragrafın üstünden de kaydırılır.
        behavior: selected ? HitTestBehavior.opaque : HitTestBehavior.translucent,
        onTap: () => ref.read(overlaySelectionProvider.notifier).select(pageId, overlay.id),
        onDoubleTap: overlay is TextBoxOverlay ? () => _editText(overlay) : null,
        onUpdate: (delta) => _controller.updateTransient((s) {
          final current = s.pageById(pageId)?.overlays.where((o) => o.id == overlay.id).firstOrNull;
          if (current == null) return s;
          return s.upsertOverlay(pageId, current.translate(geometry.deltaToPage(delta)));
        }),
        child: MouseRegion(
          opaque: selected,
          cursor: selected ? SystemMouseCursors.move : SystemMouseCursors.click,
        ),
      ),
    );
  }

  /// Seçili içeriğin sil / düzenle / boyutlandır tutamaçları (katman yığınında kardeş).
  ///
  /// Köşelere ortalanır ama sayfanın içine kaydırılır: isabet testi ebeveynin sınırında
  /// biter, dışarı taşan kısım tıklanamaz ve dokunuş görüntüleyiciye düşüp seçimi kaldırır.
  List<Widget> _selectionHandles(PageOverlay overlay, PageGeometry geometry) {
    final pageId = _pageRef.id;
    final region = _regionRect(overlay, geometry);
    final bounds = Offset.zero & widget.size;
    final l10n = AppLocalizations.of(context);
    Rect at(Offset corner, double size) =>
        _clampInto(Rect.fromCenter(center: corner, width: size, height: size), bounds);

    return [
      // Boyutlandırma tutamacı (sağ alt)
      if (overlay is BoxOverlay)
        Positioned.fromRect(
          key: ValueKey('resize:${overlay.id}'),
          rect: at(region.bottomRight, _ResizeHandle.hitSize),
          child: _TransientDrag(
            controller: _controller,
            enabled: true,
            behavior: HitTestBehavior.opaque,
            onUpdate: (delta) => _controller.updateTransient((s) {
              final current = s.pageById(pageId)?.overlays.whereType<BoxOverlay>().where((o) => o.id == overlay.id).firstOrNull;
              if (current == null) return s;
              return s.upsertOverlay(pageId, _resized(current, geometry, delta));
            }),
            child: const _ResizeHandle(),
          ),
        ),
      // Metin düzenle (sol üst)
      if (overlay is TextBoxOverlay)
        Positioned.fromRect(
          key: ValueKey('edit:${overlay.id}'),
          rect: at(region.topLeft, _HandleButton.size),
          child: _HandleButton(icon: Icons.edit, tooltip: l10n.actionEdit, onTap: () => _editText(overlay)),
        ),
      // Sil düğmesi (sağ üst)
      Positioned.fromRect(
        key: ValueKey('delete:${overlay.id}'),
        rect: at(region.topRight, _HandleButton.size),
        child: _HandleButton(
          icon: Icons.close,
          tooltip: l10n.overlayDelete,
          onTap: () {
            ref.read(overlaySelectionProvider.notifier).clear();
            _controller.removeOverlay(pageId, overlay.id);
          },
        ),
      ),
    ];
  }

  /// [r]'yi [bounds] içine kaydırır (sığmıyorsa sol-üste hizalanır).
  static Rect _clampInto(Rect r, Rect bounds) {
    final left = r.left.clamp(bounds.left, math.max<double>(bounds.left, bounds.right - r.width));
    final top = r.top.clamp(bounds.top, math.max<double>(bounds.top, bounds.bottom - r.height));
    return Rect.fromLTWH(left, top, r.width, r.height);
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

/// Sürüklemeyle geçici düzenleme (taşıma, boyutlandırma) yapan bölge.
///
/// Tanıyıcı sürüklemenin ortasında atılırsa (araç ya da seçim değişti, içerik silindi,
/// katman kalktı) onPanEnd hiç gelmez. Geçici düzenleme açık kalırsa sonraki geri alma
/// adımları bozulur; bu widget o durumda da düzenlemeyi kapatır.
class _TransientDrag extends StatefulWidget {
  const _TransientDrag({
    required this.controller,
    required this.enabled,
    required this.onUpdate,
    required this.child,
    this.behavior,
    this.onTap,
    this.onDoubleTap,
  });

  final DocumentController controller;

  /// `false`: sürükleme tanınmaz (yalnızca dokunma).
  final bool enabled;

  /// Ekrandaki kayma (piksel).
  final ValueChanged<Offset> onUpdate;
  final Widget child;
  final HitTestBehavior? behavior;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;

  @override
  State<_TransientDrag> createState() => _TransientDragState();
}

class _TransientDragState extends State<_TransientDrag> {
  /// Açık geçici düzenlemenin sahibi; `null` = sürükleme yok.
  DocumentController? _active;

  void _start(DragStartDetails _) {
    _finish();
    _active = widget.controller..beginTransientEdit();
  }

  void _update(DragUpdateDetails details) {
    if (_active != null) widget.onUpdate(details.delta);
  }

  void _finish() {
    final controller = _active;
    _active = null;
    controller?.endTransientEdit();
  }

  /// Yaşam döngüsü içinde sağlayıcı değiştirilemez: bir sonraki mikro görevde kapat.
  void _finishLater() {
    final controller = _active;
    if (controller == null) return;
    _active = null;
    scheduleMicrotask(() {
      try {
        controller.endTransientEdit();
      } catch (_) {
        // Uygulama kapanırken denetleyici de atılmış olabilir; kapatılacak geçmiş kalmadı.
      }
    });
  }

  @override
  void didUpdateWidget(_TransientDrag oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Sürükleme kapandı: GestureDetector tanıyıcıyı onPanEnd çağırmadan atacak.
    if (!widget.enabled) _finishLater();
  }

  @override
  void dispose() {
    _finishLater();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: widget.behavior,
    supportedDevices: _dragDevices,
    onTap: widget.onTap,
    onDoubleTap: widget.onDoubleTap,
    onPanStart: widget.enabled ? _start : null,
    onPanUpdate: widget.enabled ? _update : null,
    onPanEnd: widget.enabled ? (_) => _finish() : null,
    onPanCancel: widget.enabled ? _finish : null,
    child: widget.child,
  );
}

class _HandleButton extends StatelessWidget {
  const _HandleButton({required this.icon, required this.tooltip, required this.onTap});

  /// Düğmenin çapı (16 simge + 2×4 boşluk).
  static const double size = 24;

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
  const _ResizeHandle();

  /// Tutma alanı görünen düğmeden biraz büyük (parmakla tutmak kolay olsun).
  static const double hitSize = 28;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeDownRight,
      child: Center(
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
