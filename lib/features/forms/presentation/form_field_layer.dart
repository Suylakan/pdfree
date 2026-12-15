import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/pdf/models/form_field.dart';
import '../../../core/pdf/models/page_geometry.dart';
import '../../annotate/application/editor_tools.dart';
import '../../document/application/document_controller.dart';
import '../../document/domain/edit_session.dart';
import '../../document/domain/page_ref.dart';
import '../../insert/presentation/insert_flow.dart';
import '../application/form_providers.dart';

/// Sayfanın üstünde, PDF form alanlarını dolduran katman.
///
/// Alanlar PDF'in kendi görünümüyle çizilir; kullanıcı bir değeri değiştirince
/// yeni değer alanın üstüne boyanır (kaydedince PDFium alanın gerçek görünümünü
/// üretir). Yalnızca "seç" aracında etkileşimlidir. Dokunmalar görüntüleyiciyle
/// paylaşılır (alanın üstünden de kaydırılır / yakınlaştırılır).
class FormFieldLayer extends ConsumerWidget {
  const FormFieldLayer({required this.page, required this.pageIndex, required this.size, super.key});

  /// Görünüm belgesindeki sayfa (toplam dönüş bilgisini taşır).
  final PdfPage page;
  final int pageIndex;
  final Size size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(editSessionProvider);
    if (session == null || pageIndex >= session.pageCount) return const SizedBox.shrink();
    final pageRef = session.pages[pageIndex];
    // Formlar yalnızca ana belgede doldurulur (birleştirilen dosyaların alanları kaydedilemez).
    if (pageRef.sourceId != session.primarySourceId) return const SizedBox.shrink();
    final info = ref.watch(formInfoProvider(session.primarySourceId)).value;
    if (info == null) return const SizedBox.shrink();
    final widgets = info.onPage(pageRef.sourceIndex);
    if (widgets.isEmpty) return const SizedBox.shrink();

    final interactive = ref.watch(editorToolProvider) == EditorTool.select;
    final highlight = ref.watch(formHighlightProvider);
    final editing = ref.watch(formEditingProvider);
    if (!interactive && editing != null) {
      // Başka araca geçildi: yerinde düzenleme kapanır (build sırasında sağlayıcı değişmez).
      Future.microtask(() => ref.read(formEditingProvider.notifier).stop());
    }
    final turns = page.rotation.index;
    final geometry = PageGeometry(
      unrotatedSize: PageGeometry.unrotate(Size(page.width, page.height), turns),
      quarterTurns: turns,
      viewRect: Offset.zero & size,
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final w in widgets)
          Positioned.fromRect(
            rect: geometry.rectToView(w.rect),
            child: _FormFieldView(
              key: ValueKey((pageRef.id, w.annotIndex)),
              widget: w,
              info: info,
              session: session,
              pageRef: pageRef,
              page: page,
              geometry: geometry,
              interactive: interactive,
              highlight: highlight,
              editing: editing == FormFieldKey(pageRef.id, w.annotIndex),
            ),
          ),
      ],
    );
  }
}

class _FormFieldView extends ConsumerWidget {
  const _FormFieldView({
    required this.widget,
    required this.info,
    required this.session,
    required this.pageRef,
    required this.page,
    required this.geometry,
    required this.interactive,
    required this.highlight,
    required this.editing,
    super.key,
  });

  final FormWidget widget;
  final FormInfo info;
  final EditSession session;
  final PageRef pageRef;
  final PdfPage page;
  final PageGeometry geometry;
  final bool interactive;
  final bool highlight;
  final bool editing;

  String get _value => session.formValues[widget.name] ?? info.originalValue(widget.name);

  /// Değer dosyadakinden farklı mı? (Farklıysa PDF'in eski görünümü örtülür.)
  bool get _changed => session.formValues.containsKey(widget.name) && _value != info.originalValue(widget.name);

  DocumentController _controller(WidgetRef ref) => ref.read(documentControllerProvider.notifier);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final isSignature = widget.kind == FormFieldKind.signature;
    final active = interactive && (widget.isFillable || isSignature);

    Widget content = const SizedBox.expand();
    if (editing && interactive && widget.kind == FormFieldKind.text) {
      content = _InlineTextEditor(
        fieldKey: FormFieldKey(pageRef.id, widget.annotIndex),
        widget: widget,
        initial: _value,
        scale: geometry.scale,
      );
    } else if (_changed) {
      content = _ValuePainter(widget: widget, value: _value, scale: geometry.scale);
    }
    // İçerik sayfa döndürülmüşse onunla birlikte döner (metin sayfaya göre dik kalır).
    if (geometry.quarterTurns != 0) content = RotatedBox(quarterTurns: geometry.quarterTurns, child: content);

    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        color: highlight && active && !editing ? scheme.primary.withValues(alpha: 0.10) : null,
        border: editing
            ? Border.all(color: scheme.primary, width: 1.5)
            : (highlight && active ? Border.all(color: scheme.primary.withValues(alpha: 0.45), width: 0.8) : null),
      ),
      child: content,
    );
    if (!active || editing) return decorated;

    return MouseRegion(
      cursor: widget.kind == FormFieldKind.text ? SystemMouseCursors.text : SystemMouseCursors.click,
      opaque: false,
      child: widget.kind == FormFieldKind.checkbox || widget.kind == FormFieldKind.radio
          // Kutu / radyo: hareket yarışmasına girmeden ANINDA değişir.
          ? _QuickTap(
              onTap: (globalPosition) => _onTap(context, ref, globalPosition),
              child: IgnorePointer(child: decorated),
            )
          // Metin / liste / imza: dokunma yarışmayı kazanır, böylece görüntüleyici
          // aynı dokunuşla odağı geri almaz (açılan düzenleyici hemen kapanmaz).
          // Yarı saydam: sürükleme ve iki parmak yine görüntüleyiciye ulaşır.
          : GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapUp: (details) => _onTap(context, ref, details.globalPosition),
              child: IgnorePointer(child: decorated),
            ),
    );
  }

  Future<void> _onTap(BuildContext context, WidgetRef ref, Offset globalPosition) async {
    final controller = _controller(ref);
    if (controller.isSaving) return;
    ref.read(overlaySelectionProvider.notifier).clear();
    switch (widget.kind) {
      case FormFieldKind.text:
        ref.read(formEditingProvider.notifier).edit(FormFieldKey(pageRef.id, widget.annotIndex));
      case FormFieldKind.checkbox:
        controller.setFormValue(widget.name, widget.isOnFor(_value) ? kFormOff : widget.exportValue);
      case FormFieldKind.radio:
        if (!widget.isOnFor(_value)) controller.setFormValue(widget.name, widget.exportValue);
      case FormFieldKind.combo || FormFieldKind.list:
        await _chooseOption(context, ref, globalPosition);
      case FormFieldKind.signature:
        await insertSignature(ref, context, page: page, pageRef: pageRef, into: widget.rect);
      default:
        break;
    }
  }

  Future<void> _chooseOption(BuildContext context, WidgetRef ref, Offset at) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final current = _value;
    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(Rect.fromLTWH(at.dx, at.dy, 1, 1), Offset.zero & overlay.size),
      items: [
        for (final option in widget.options)
          CheckedPopupMenuItem<String>(value: option, checked: option == current, child: Text(option)),
      ],
    );
    if (picked != null) _controller(ref).setFormValue(widget.name, picked);
  }
}

/// Hareket yarışmasına (gesture arena) girmeden dokunmayı algılar: basıp kısa sürede,
/// yerinden pek oynamadan bırakılan işaretçi = dokunma. Olaylar görüntüleyiciye de
/// ulaşır (yarı saydam), böylece alanın üstünden kaydırma ve yakınlaştırma sürer.
class _QuickTap extends StatefulWidget {
  const _QuickTap({required this.onTap, required this.child});

  final void Function(Offset globalPosition) onTap;
  final Widget child;

  @override
  State<_QuickTap> createState() => _QuickTapState();
}

class _QuickTapState extends State<_QuickTap> {
  int? _pointer;
  Offset _down = Offset.zero;
  int _epoch = 0;
  final Stopwatch _clock = Stopwatch();

  @override
  Widget build(BuildContext context) {
    final tracker = _TouchTracker.instance;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        // İzleyici bu olayı henüz saymadı: başka bir parmak zaten basılıysa yakınlaştırmadır.
        // Kaydırma (savurma) az önce bittiyse bu dokunuş onu durdurmak içindir.
        if (tracker.activePointers > 0 ||
            tracker.recentlyDragged ||
            (e.kind == PointerDeviceKind.mouse && e.buttons != kPrimaryButton)) {
          _pointer = null;
          return;
        }
        _pointer = e.pointer;
        _down = e.position;
        _epoch = tracker.multiTouchEpoch;
        _clock
          ..reset()
          ..start();
      },
      onPointerUp: (e) {
        if (e.pointer != _pointer) return;
        _pointer = null;
        // Basılıyken ikinci parmak değdiyse (sonra kalksa bile) dokunma değildir.
        if (tracker.multiTouchEpoch != _epoch) return;
        final slop = e.kind == PointerDeviceKind.touch ? kTouchSlop : kPrecisePointerHitSlop * 2;
        if ((e.position - _down).distance <= slop && _clock.elapsed < const Duration(milliseconds: 600)) {
          widget.onTap(e.position);
        }
      },
      onPointerCancel: (e) {
        if (e.pointer == _pointer) _pointer = null;
      },
      child: widget.child,
    );
  }
}

/// Uygulamanın her yerindeki işaretçileri izler (alanın dışında kalan ikinci parmak dahil).
class _TouchTracker {
  _TouchTracker._() {
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onEvent);
  }

  static final _TouchTracker instance = _TouchTracker._();

  final Map<int, Offset> _down = {};
  final Set<int> _dragged = {};
  DateTime _lastDragEnd = DateTime.fromMillisecondsSinceEpoch(0);

  /// Bir parmak diğeri basılıyken her değdiğinde artar.
  int multiTouchEpoch = 0;

  int get activePointers => _down.length;

  /// Parmakla sürükleme (kaydırma) son 0,8 saniye içinde mi bitti?
  bool get recentlyDragged => DateTime.now().difference(_lastDragEnd) < const Duration(milliseconds: 800);

  void _onEvent(PointerEvent e) {
    if (e is PointerDownEvent) {
      if (_down.isNotEmpty) multiTouchEpoch++;
      _down[e.pointer] = e.position;
    } else if (e is PointerMoveEvent) {
      final start = _down[e.pointer];
      if (start != null && e.kind != PointerDeviceKind.mouse && (e.position - start).distance > kTouchSlop) {
        _dragged.add(e.pointer);
      }
    } else if (e is PointerUpEvent || e is PointerCancelEvent) {
      if (_dragged.remove(e.pointer)) _lastDragEnd = DateTime.now();
      _down.remove(e.pointer);
    }
  }
}

/// Değiştirilmiş değeri alanın üstüne boyar (PDF'teki eski görünümü örterek).
class _ValuePainter extends StatelessWidget {
  const _ValuePainter({required this.widget, required this.value, required this.scale});

  final FormWidget widget;
  final String value;
  final double scale;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF000000);
    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight;
        final w = constraints.maxWidth;
        switch (widget.kind) {
          case FormFieldKind.checkbox || FormFieldKind.radio:
            final on = widget.isOnFor(value);
            final side = (h < w ? h : w) * 0.8;
            return ColoredBox(
              color: const Color(0xFFFFFFFF),
              child: Center(
                child: on
                    ? Icon(widget.kind == FormFieldKind.radio ? Icons.circle : Icons.check, size: side, color: ink)
                    : const SizedBox.shrink(),
              ),
            );
          default:
            final fontSize = _fontSize(widget, h / scale) * scale;
            final shown = widget.isPassword ? '•' * value.length : value;
            return ColoredBox(
              color: const Color(0xFFFFFFFF),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 2 * scale),
                child: Align(
                  alignment: widget.multiline ? Alignment.topLeft : Alignment.centerLeft,
                  child: Text(
                    shown,
                    maxLines: widget.multiline ? null : 1,
                    overflow: TextOverflow.clip,
                    softWrap: widget.multiline,
                    style: TextStyle(fontSize: fontSize, color: ink, height: 1.15),
                  ),
                ),
              ),
            );
        }
      },
    );
  }
}

/// Alan yazı boyutu (punto): PDF'te verilmişse o, değilse kutu yüksekliğine göre.
double _fontSize(FormWidget widget, double heightPt) {
  if (widget.fontSize > 0) return widget.fontSize;
  if (widget.multiline) return 10;
  return (heightPt * 0.62).clamp(6.0, 14.0);
}

/// Metin alanını yerinde düzenler. Yazarken her değişiklik aynı geri alma adımına
/// yazılır (alandan çıkınca tek adım olur). Enter / Tab: bitir; Esc: vazgeç.
class _InlineTextEditor extends ConsumerStatefulWidget {
  const _InlineTextEditor({required this.fieldKey, required this.widget, required this.initial, required this.scale});

  final FormFieldKey fieldKey;
  final FormWidget widget;
  final String initial;
  final double scale;

  @override
  ConsumerState<_InlineTextEditor> createState() => _InlineTextEditorState();
}

class _InlineTextEditorState extends ConsumerState<_InlineTextEditor> {
  late final TextEditingController _text = TextEditingController(text: widget.initial);
  final FocusNode _focus = FocusNode();
  late final DocumentController _controller = ref.read(documentControllerProvider.notifier);
  late final FormEditingController _editing = ref.read(formEditingProvider.notifier);
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
    // Sağlayıcılar yaşam döngüsü (build) içinde değiştirilmez: düzenleme bir sonraki karede başlar.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _done) return;
      _controller.beginTransientEdit();
      _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    // Kaydırınca sayfa katmanı kalkabilir; düzenleme bir sonraki mikro görevde tek adım olur.
    if (!_done) {
      _done = true;
      final controller = _controller;
      Future.microtask(controller.endTransientEdit);
    }
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final name = widget.widget.name;
    _controller.updateTransient((s) => s.setFormValue(name, value));
  }

  /// Düzenlemeyi bitirir: yazılanlar tek geri alma adımı olur, düzenleyici kapanır.
  ///
  /// Odak kaybı düzenlemeyi BİTİRMEZ: sayfayı kaydırmak / yakınlaştırmak ya da başka
  /// pencereye geçmek alanı kapatmasın. Bitiş: Enter, Tab, Esc, sayfada başka yere
  /// dokunma, başka alan ya da araç seçme.
  void _finish() {
    if (_done) return;
    _done = true;
    _controller.endTransientEdit();
    // Bu arada başka bir alan düzenlemeye açıldıysa ona dokunulmaz.
    final key = widget.fieldKey;
    Future.microtask(() => _editing.stopIf(key));
  }

  /// Vazgeç: oturum düzenleme öncesine döner, geçmişe adım eklenmez.
  void _cancel() {
    if (_done) return;
    _controller.cancelTransientEdit();
    _finish();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.widget;
    final heightPt = w.rect.height;
    final fontSize = _fontSize(w, heightPt) * widget.scale;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _cancel,
        const SingleActivator(LogicalKeyboardKey.tab): _finish,
        if (!w.multiline) const SingleActivator(LogicalKeyboardKey.enter): _finish,
      },
      child: ColoredBox(
        color: const Color(0xFFFFFFFF),
        child: TextField(
          controller: _text,
          focusNode: _focus,
          onChanged: _onChanged,
          onSubmitted: (_) => _finish(),
          // Dışarı basmak (ör. kaydırmaya başlamak) odağı bırakmaz; bitirme dokunuşla olur.
          onTapOutside: (_) {},
          obscureText: w.isPassword,
          maxLines: w.multiline ? null : 1,
          expands: w.multiline,
          // PDF'teki /MaxLen: ekranda görülen ile kaydedilen aynı olsun.
          inputFormatters: [if (w.maxLength > 0) LengthLimitingTextInputFormatter(w.maxLength)],
          textAlignVertical: w.multiline ? TextAlignVertical.top : TextAlignVertical.center,
          style: TextStyle(fontSize: fontSize, color: const Color(0xFF000000), height: 1.15),
          cursorColor: Theme.of(context).colorScheme.primary,
          decoration: InputDecoration(
            isCollapsed: true,
            border: InputBorder.none,
            contentPadding: EdgeInsets.symmetric(horizontal: 2 * widget.scale),
          ),
        ),
      ),
    );
  }
}
