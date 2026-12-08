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
    if (editing && widget.kind == FormFieldKind.text) {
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
  final Stopwatch _clock = Stopwatch();

  /// Aynı anda ikinci parmak değdiyse (yakınlaştırma) dokunma sayılmaz.
  int _pointers = 0;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        _pointers++;
        // Yalnızca birincil düğme / tek parmak.
        if (_pointers > 1 || (e.kind == PointerDeviceKind.mouse && e.buttons != kPrimaryButton)) {
          _pointer = null;
          return;
        }
        _pointer = e.pointer;
        _down = e.position;
        _clock
          ..reset()
          ..start();
      },
      onPointerUp: (e) {
        _pointers = (_pointers - 1).clamp(0, 10);
        if (e.pointer != _pointer) return;
        _pointer = null;
        final slop = e.kind == PointerDeviceKind.touch ? kTouchSlop : kPrecisePointerHitSlop * 2;
        if ((e.position - _down).distance <= slop && _clock.elapsed < const Duration(milliseconds: 600)) {
          widget.onTap(e.position);
        }
      },
      onPointerCancel: (e) {
        _pointers = (_pointers - 1).clamp(0, 10);
        if (e.pointer == _pointer) _pointer = null;
      },
      child: widget.child,
    );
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
    _controller.beginTransientEdit();
    _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
    _focus.addListener(() {
      if (!_focus.hasFocus) _finish();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _finish();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final name = widget.widget.name;
    _controller.updateTransient((s) => s.setFormValue(name, value));
  }

  /// Düzenlemeyi bitirir (değer zaten yazıldı; yalnızca geri alma adımı kapanır).
  void _finish() {
    if (_done) return;
    _done = true;
    _controller.endTransientEdit();
    // Yaşam döngüsü içinde başka sağlayıcı değiştirilmez. Bu arada başka bir alan
    // düzenlemeye açıldıysa ona dokunulmaz.
    final key = widget.fieldKey;
    Future.microtask(() => _editing.stopIf(key));
  }

  void _cancel() {
    final name = widget.widget.name;
    _controller.updateTransient((s) => s.setFormValue(name, widget.initial));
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
          obscureText: w.isPassword,
          maxLines: w.multiline ? null : 1,
          expands: w.multiline,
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
