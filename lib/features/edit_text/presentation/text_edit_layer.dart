import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/pdf/models/page_geometry.dart';
import '../../../core/pdf/models/page_overlay.dart';
import '../../../core/pdf/text_lines.dart';
import '../../../l10n/app_localizations.dart';
import '../../document/application/embedded_font.dart';
import '../../document/domain/page_ref.dart';
import '../../document/presentation/save_flow.dart' show showMessage;
import '../../document/presentation/widgets/supported_characters.dart';
import '../application/text_line_edit.dart';

/// "Metni düzenle" aracı: düzenlenebilir satırlar hafifçe çerçevelenir; satıra dokununca
/// satırın yerinde bir metin alanı açılır. Enter uygular, Esc vazgeçer.
class TextEditLayer extends ConsumerStatefulWidget {
  const TextEditLayer({
    required this.page,
    required this.pageRef,
    required this.geometry,
    this.viewerController,
    super.key,
  });

  /// Görünüm belgesindeki sayfa (zemin rengi örneklemek için çizilir).
  final PdfPage page;
  final PageRef pageRef;
  final PageGeometry geometry;

  /// Klavye açılınca satırı görünür alana kaydırmak için.
  final PdfViewerController? viewerController;

  @override
  ConsumerState<TextEditLayer> createState() => _TextEditLayerState();
}

class _TextEditLayerState extends ConsumerState<TextEditLayer> {
  SourcePageKey get _key => (sourceId: widget.pageRef.sourceId, sourceIndex: widget.pageRef.sourceIndex);

  TextLineEditController get _edits => ref.read(textLineEditProvider.notifier);

  @override
  Widget build(BuildContext context) {
    final lines = ref.watch(textLinesProvider(_key));
    ref.watch(embeddedFontCoverageProvider); // düzenleyici açılınca hazır olsun
    final active = ref.watch(textLineEditProvider);
    final editing = active?.pageId == widget.pageRef.id ? active : null;
    final scheme = Theme.of(context).colorScheme;
    final edits = widget.pageRef.overlays.whereType<TextEditOverlay>().toList();
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _LineOutlinePainter(
                lines: lines.value ?? const [],
                edited: [for (final e in edits) e.line],
                geometry: widget.geometry,
                color: scheme.primary,
                editedColor: scheme.tertiary,
              ),
            ),
          ),
        ),
        // Yarı saydam: sürükleme ve iki parmak görüntüleyiciye ulaşır (sayfa kaydırılabilir).
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTapUp: (d) => _onTap(d.localPosition, lines),
            child: const MouseRegion(opaque: false, cursor: SystemMouseCursors.text),
          ),
        ),
        if (editing != null) _inlineEditor(editing, scheme),
      ],
    );
  }

  // ------------------------------------------------------------------ Dokunma

  void _onTap(Offset viewPoint, AsyncValue<List<PdfTextLine>> lines) {
    // Açık düzenleyici (başka sayfada da olabilir) kapanır; dokunulan yerde satır varsa ona geçilir.
    final wasEditing = ref.read(textLineEditProvider) != null;
    _edits.finish();
    final l10n = AppLocalizations.of(context);
    final all = lines.value;
    if (all == null) {
      if (lines.isLoading) showMessage(context, l10n.editTextLoading);
      return;
    }
    if (all.isEmpty) {
      if (!wasEditing) showMessage(context, l10n.editTextNoText);
      return;
    }
    final point = widget.geometry.toPage(viewPoint);
    PdfTextLine? hit;
    var hitArea = double.infinity;
    for (final line in all) {
      final band = line.bounds.inflate(2);
      final area = band.width * band.height;
      if (band.contains(point) && area < hitArea) {
        hit = line;
        hitArea = area;
      }
    }
    if (hit == null) {
      if (!wasEditing) showMessage(context, l10n.editTextNoLine);
      return;
    }
    final line = hit;
    final existing = _existingEdit(line);
    final text = existing?.text ?? line.text;
    // İmleç dokunulan yere yakın: satır boyunca orantılı konum.
    final along = line.alongOf(point);
    final width = math.max(1.0, line.alongOf(line.bounds.bottomRight).abs());
    final cursor = (text.length * (along / width)).round().clamp(0, text.length);
    if (_isHorizontal(line)) {
      _edits.open(widget.pageRef.id, line, existing: existing, cursor: cursor, sampleCover: () => _sampleBackground(line));
    } else {
      _editInDialog(line, existing);
    }
  }

  TextEditOverlay? _existingEdit(PdfTextLine line) {
    for (final o in widget.pageRef.overlays.whereType<TextEditOverlay>()) {
      if (o.line.text == line.text && o.line.first.index == line.first.index) return o;
    }
    return null;
  }

  /// Satır ekranda soldan sağa yatay mı? (Değilse düzenleme pencerede yapılır.)
  bool _isHorizontal(PdfTextLine line) {
    final g = widget.geometry;
    final v = g.toView(line.first.origin + line.first.direction) - g.toView(line.first.origin);
    return v.dx > 0 && v.dy.abs() < 0.02 * v.distance;
  }

  // ------------------------------------------------------------------ Düzenleyici

  Widget _inlineEditor(ActiveLineEdit editing, ColorScheme scheme) {
    final g = widget.geometry;
    final line = editing.line;
    final style = line.dominant;
    final rect = g.rectToView(line.bounds);
    final fontSize = math.max(10.0, style.fontSize * g.scale);
    final width = math.max(rect.width * 1.25 + 2 * fontSize, 160.0);
    final height = math.max(rect.height, fontSize * 1.4) + 8;
    final area = Rect.fromLTWH(rect.left - 4, rect.center.dy - height / 2, width, height);
    // Sayfa kaydırılıp geri gelince alan yeniden kurulur: yazılmış metinle açılır.
    final current = widget.pageRef.overlays.where((o) => o.id == editing.overlayId).firstOrNull;
    return Positioned.fromRect(
      rect: area,
      child: _LineEditor(
        key: ValueKey(editing.overlayId),
        initial: current is TextEditOverlay ? current.text : line.text,
        original: line.text,
        cursor: editing.cursor,
        formatter: SupportedCharacters(_isSupported(line), _onUnsupported),
        style: TextStyle(
          fontFamily: 'NotoSans',
          fontSize: fontSize,
          height: 1.2,
          color: Color(style.color).withValues(alpha: 1),
          fontWeight: style.bold ? FontWeight.bold : FontWeight.normal,
          fontStyle: style.italic ? FontStyle.italic : FontStyle.normal,
        ),
        borderColor: scheme.primary,
        onChanged: _edits.change,
        onDone: _edits.finish,
        onCancel: _edits.cancel,
        onReveal: () => _reveal(area),
      ),
    );
  }

  /// Karakter kaydedilebilir mi? Satırda zaten geçenler özgün fontta vardır; diğerleri
  /// gömülü yedek fontta olmalıdır.
  bool Function(int rune) _isSupported(PdfTextLine line) {
    final own = line.text.runes.toSet();
    return (rune) => own.contains(rune) || (ref.read(embeddedFontCoverageProvider).value?.has(rune) ?? true);
  }

  void _onUnsupported(String characters) {
    if (mounted) showMessage(context, AppLocalizations.of(context).editTextUnsupported(characters));
  }

  /// Düzenlenen satırı (ekran klavyesi açıldıktan sonra da) görünür alana kaydırır.
  void _reveal(Rect area) {
    final viewer = widget.viewerController;
    if (!mounted || viewer == null || !viewer.isReady) return;
    final index = widget.page.pageNumber - 1;
    final pages = viewer.layout.pageLayouts;
    if (index < 0 || index >= pages.length || widget.geometry.viewRect.width <= 0) return;
    final page = pages[index];
    final k = page.width / widget.geometry.viewRect.width;
    final visible = viewer.visibleRect;
    // Görünümden geniş satırda yakınlaştırma değişmesin: satırın görünen kısmı yeterli.
    final left = page.left + area.left * k;
    final width = math.min(area.width * k, visible.width * 0.8);
    final x = left < visible.left && left + area.width * k > visible.left + width ? visible.left + visible.width * 0.1 : left;
    viewer.ensureVisible(Rect.fromLTWH(x, page.top + area.top * k, width, area.height * k), margin: 8);
  }

  Future<void> _editInDialog(PdfTextLine line, TextEditOverlay? existing) async {
    final text = await showDialog<String>(
      context: context,
      builder: (context) => _LineDialog(
        initial: existing?.text ?? line.text,
        isSupported: _isSupported(line),
      ),
    );
    if (text == null || !mounted) return;
    _edits.apply(widget.pageRef.id, line, text, existing: existing, sampleCover: () => _sampleBackground(line));
  }

  /// Satırın çevresindeki zemin rengi (önizlemede özgün satırı örtmek için): satır
  /// kutusunun kenarındaki piksellerin en sık rengi.
  Future<int> _sampleBackground(PdfTextLine line) async {
    try {
      final g = widget.geometry;
      final view = g.rectToView(line.bounds);
      final s = g.scale;
      const k = 2.0; // punto başına piksel
      final r = Rect.fromLTRB(view.left / s, view.top / s, view.right / s, view.bottom / s).inflate(2);
      final x = (r.left * k).floor();
      final y = (r.top * k).floor();
      final w = math.max(2, (r.width * k).ceil());
      final h = math.max(2, (r.height * k).ceil());
      final image = await widget.page.render(
        x: x,
        y: y,
        width: w,
        height: h,
        fullWidth: widget.page.width * k,
        fullHeight: widget.page.height * k,
        backgroundColor: 0xFFFFFFFF,
      );
      if (image == null) return 0xFFFFFFFF;
      try {
        final px = image.pixels; // BGRA
        final counts = <int, int>{};
        final sums = <int, List<int>>{};
        void add(int i) {
          final b = px[i];
          final gr = px[i + 1];
          final rd = px[i + 2];
          final bin = (rd >> 4) << 8 | (gr >> 4) << 4 | (b >> 4);
          counts[bin] = (counts[bin] ?? 0) + 1;
          final sum = sums[bin] ??= [0, 0, 0];
          sum[0] += rd;
          sum[1] += gr;
          sum[2] += b;
        }

        for (var xx = 0; xx < image.width; xx++) {
          add(xx * 4);
          add(((image.height - 1) * image.width + xx) * 4);
        }
        for (var yy = 0; yy < image.height; yy++) {
          add(yy * image.width * 4);
          add((yy * image.width + image.width - 1) * 4);
        }
        final best = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
        final sum = sums[best.key]!;
        final n = best.value;
        return 0xFF000000 | (sum[0] ~/ n) << 16 | (sum[1] ~/ n) << 8 | (sum[2] ~/ n);
      } finally {
        image.dispose();
      }
    } catch (_) {
      return 0xFFFFFFFF;
    }
  }
}

/// Ekranda yatay olmayan satırlar için düzenleme penceresi.
class _LineDialog extends StatefulWidget {
  const _LineDialog({required this.initial, required this.isSupported});

  final String initial;
  final bool Function(int rune) isSupported;

  @override
  State<_LineDialog> createState() => _LineDialogState();
}

class _LineDialogState extends State<_LineDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _rejected;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final rejected = _rejected;
    return AlertDialog(
      title: Text(l10n.editTextDialogTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        inputFormatters: [SupportedCharacters(widget.isSupported, (c) => setState(() => _rejected = c))],
        decoration: InputDecoration(
          errorText: rejected == null ? null : l10n.editTextUnsupported(rejected),
          errorMaxLines: 3,
        ),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(onPressed: () => Navigator.pop(context, _controller.text), child: Text(l10n.actionApply)),
      ],
    );
  }
}

/// Satır yerindeki metin alanı.
class _LineEditor extends StatefulWidget {
  const _LineEditor({
    required this.initial,
    required this.original,
    required this.cursor,
    required this.formatter,
    required this.style,
    required this.borderColor,
    required this.onChanged,
    required this.onDone,
    required this.onCancel,
    required this.onReveal,
    super.key,
  });

  final String initial;
  final String original;
  final int cursor;
  final TextInputFormatter formatter;
  final TextStyle style;
  final Color borderColor;
  final ValueChanged<String> onChanged;
  final VoidCallback onDone;
  final VoidCallback onCancel;

  /// Alanı görünür bölgeye kaydırır.
  final VoidCallback onReveal;

  @override
  State<_LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<_LineEditor> with WidgetsBindingObserver {
  late final _initial = widget.initial;
  late final _controller = TextEditingController(text: _initial)
    ..selection = TextSelection.collapsed(offset: widget.cursor.clamp(0, _initial.length));
  final _focus = FocusNode();
  Timer? _revealTimer;
  double _keyboard = 0;
  var _closed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
      ..addObserver(this)
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        _focus.requestFocus();
        widget.onReveal();
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keyboard = View.of(context).viewInsets.bottom;
  }

  /// Ekran klavyesi açılıp kapanınca satır klavyenin altında kalmasın.
  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final keyboard = View.of(context).viewInsets.bottom;
    if (keyboard == _keyboard) return;
    _keyboard = keyboard;
    _revealTimer?.cancel();
    _revealTimer = Timer(const Duration(milliseconds: 150), () {
      if (mounted) widget.onReveal();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _revealTimer?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _close(VoidCallback action) {
    if (_closed) return;
    _closed = true;
    _releaseFocus();
    action();
  }

  void _done() => _close(widget.onDone);

  /// Odak düzenleyiciye (kısayolların bağlı olduğu düğüme) geri verilir; yoksa alan
  /// kapanınca odak kök kapsama düşer ve Ctrl+Z gibi kısayollar çalışmaz.
  void _releaseFocus() {
    if (_focus.hasFocus) _focus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final changed = _initial != widget.original;
    return Focus(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
          _close(widget.onCancel);
          return KeyEventResult.handled;
        }
        // Tab odağı araç çubuğuna taşımasın: satır düzenlemesini bitirir.
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.tab) {
          _done();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Material(
        elevation: 3,
        borderRadius: BorderRadius.circular(4),
        color: Theme.of(context).colorScheme.surface,
        child: Tooltip(
          message: l10n.editTextHint,
          waitDuration: const Duration(milliseconds: 600),
          child: TextField(
            controller: _controller,
            focusNode: _focus,
            maxLines: 1,
            style: widget.style,
            textInputAction: TextInputAction.done,
            // Varsayılan "bitti" davranışı odağı kapsama bırakır; kapanışı biz yönetiriz.
            onEditingComplete: () {},
            inputFormatters: [widget.formatter],
            onChanged: widget.onChanged,
            onSubmitted: (_) => _done(),
            // Dışarı dokunma sayfa katmanında (parmak kalkınca) uygulanır: sayfayı kaydırmak ya
            // da yakınlaştırmak düzenleyiciyi ve klavyeyi kapatmasın.
            onTapOutside: (_) {},
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              border: OutlineInputBorder(borderSide: BorderSide(color: widget.borderColor)),
              focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: widget.borderColor, width: 2)),
              suffixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              suffixIcon: changed
                  ? IconButton(
                      tooltip: l10n.editTextRestore,
                      iconSize: 18,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.restore),
                      onPressed: () {
                        _controller.text = widget.original;
                        widget.onChanged(widget.original);
                        _done();
                      },
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Düzenlenebilir satırların ince çerçeveleri (düzenlenmiş olanlar farklı renkte).
class _LineOutlinePainter extends CustomPainter {
  _LineOutlinePainter({
    required this.lines,
    required this.edited,
    required this.geometry,
    required this.color,
    required this.editedColor,
  });

  final List<PdfTextLine> lines;
  final List<PdfTextLine> edited;
  final PageGeometry geometry;
  final Color color;
  final Color editedColor;

  @override
  void paint(Canvas canvas, Size size) {
    final normal = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color.withValues(alpha: 0.35);
    final done = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = editedColor.withValues(alpha: 0.8);
    final editedKeys = {for (final l in edited) (l.first.index, l.text)};
    for (final line in lines) {
      final isEdited = editedKeys.contains((line.first.index, line.text));
      final r = geometry.rectToView(line.bounds).inflate(1.5);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(2)), isEdited ? done : normal);
    }
  }

  @override
  bool shouldRepaint(_LineOutlinePainter old) =>
      !identical(old.lines, lines) || old.edited.length != edited.length || old.geometry != geometry || old.color != color;
}
