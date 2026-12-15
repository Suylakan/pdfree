import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/pdf/models/page_geometry.dart';
import '../../../core/pdf/models/page_overlay.dart';
import '../../../core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import '../../../core/pdf/text_lines.dart';
import '../../../core/utils/ids.dart';
import '../../../l10n/app_localizations.dart';
import '../../document/application/document_controller.dart';
import '../../document/domain/page_ref.dart';
import '../../document/presentation/save_flow.dart' show showMessage;

/// Kaynak sayfa anahtarı (aynı kaynak sayfası farklı konumlarda da aynı metne sahiptir).
typedef SourcePageKey = ({String sourceId, int sourceIndex});

/// Bir kaynak sayfanın düzenlenebilir metin satırları (araç açıkken okunur, sonra bırakılır).
final textLinesProvider = FutureProvider.autoDispose.family<List<PdfTextLine>, SourcePageKey>((ref, key) async {
  final objects = await ref.watch(pdfEngineProvider).readTextObjects(key.sourceId, key.sourceIndex);
  return groupTextLines(objects);
});

/// "Metni düzenle" aracı: düzenlenebilir satırlar hafifçe çerçevelenir; satıra dokununca
/// satırın yerinde bir metin alanı açılır. Enter uygular, Esc vazgeçer.
class TextEditLayer extends ConsumerStatefulWidget {
  const TextEditLayer({required this.page, required this.pageRef, required this.geometry, super.key});

  /// Görünüm belgesindeki sayfa (zemin rengi örneklemek için çizilir).
  final PdfPage page;
  final PageRef pageRef;
  final PageGeometry geometry;

  @override
  ConsumerState<TextEditLayer> createState() => _TextEditLayerState();
}

class _TextEditLayerState extends ConsumerState<TextEditLayer> {
  /// Açık düzenleyici: satır, (varsa) mevcut düzenleme ve imlecin başlangıç konumu.
  ({PdfTextLine line, TextEditOverlay? existing, int cursor})? _editing;

  SourcePageKey get _key => (sourceId: widget.pageRef.sourceId, sourceIndex: widget.pageRef.sourceIndex);

  @override
  void didUpdateWidget(TextEditLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Yuvadaki sayfa değiştiyse açık düzenleyici kapanır.
    if (oldWidget.pageRef.id != widget.pageRef.id) _editing = null;
  }

  @override
  Widget build(BuildContext context) {
    final lines = ref.watch(textLinesProvider(_key));
    final scheme = Theme.of(context).colorScheme;
    final edits = widget.pageRef.overlays.whereType<TextEditOverlay>().toList();
    final editing = _editing;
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
    if (_editing != null) return; // açık düzenleyici önce kapanır (dışarı dokunma uygular)
    final l10n = AppLocalizations.of(context);
    final all = lines.value;
    if (all == null) {
      if (lines.isLoading) showMessage(context, l10n.editTextLoading);
      return;
    }
    if (all.isEmpty) {
      showMessage(context, l10n.editTextNoText);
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
      showMessage(context, l10n.editTextNoLine);
      return;
    }
    final existing = _existingEdit(hit);
    final text = existing?.text ?? hit.text;
    // İmleç dokunulan yere yakın: satır boyunca orantılı konum.
    final along = hit.alongOf(point);
    final width = math.max(1.0, hit.alongOf(hit.bounds.bottomRight).abs());
    final cursor = (text.length * (along / width)).round().clamp(0, text.length);
    if (_isHorizontal(hit)) {
      setState(() => _editing = (line: hit!, existing: existing, cursor: cursor));
    } else {
      _editInDialog(hit, existing);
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

  Widget _inlineEditor(({PdfTextLine line, TextEditOverlay? existing, int cursor}) editing, ColorScheme scheme) {
    final g = widget.geometry;
    final line = editing.line;
    final style = line.dominant;
    final rect = g.rectToView(line.bounds);
    final fontSize = math.max(10.0, style.fontSize * g.scale);
    final width = math.max(rect.width * 1.25 + 2 * fontSize, 160.0);
    final height = math.max(rect.height, fontSize * 1.4) + 8;
    return Positioned(
      left: rect.left - 4,
      top: rect.center.dy - height / 2,
      width: width,
      height: height,
      child: _LineEditor(
        key: ValueKey(line.first.index),
        initial: editing.existing?.text ?? line.text,
        original: line.text,
        cursor: editing.cursor,
        style: TextStyle(
          fontFamily: 'NotoSans',
          fontSize: fontSize,
          height: 1.2,
          color: Color(style.color).withValues(alpha: 1),
          fontWeight: style.bold ? FontWeight.bold : FontWeight.normal,
          fontStyle: style.italic ? FontStyle.italic : FontStyle.normal,
        ),
        borderColor: scheme.primary,
        onDone: (text) => _commit(editing.line, editing.existing, text),
        onCancel: () => setState(() => _editing = null),
      ),
    );
  }

  Future<void> _editInDialog(PdfTextLine line, TextEditOverlay? existing) async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController(text: existing?.text ?? line.text);
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.editTextDialogTitle),
        content: TextField(
          controller: controller,
          autofocus: true,
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: Text(l10n.actionApply)),
        ],
      ),
    );
    controller.dispose();
    if (text != null && mounted) await _commit(line, existing, text);
  }

  /// Düzenlemeyi oturuma yazar (tek geri alma adımı). Özgün metne dönüldüyse düzenleme kalkar.
  Future<void> _commit(PdfTextLine line, TextEditOverlay? existing, String text) async {
    setState(() => _editing = null);
    final controller = ref.read(documentControllerProvider.notifier);
    final pageId = widget.pageRef.id;
    if (text == line.text) {
      if (existing != null) controller.removeOverlay(pageId, existing.id);
      return;
    }
    if (existing != null) {
      if (existing.text != text) controller.upsertOverlay(pageId, existing.withText(text));
      return;
    }
    final cover = await _sampleBackground(line);
    if (!mounted) return;
    controller.upsertOverlay(pageId, TextEditOverlay(id: newId('t'), line: line, text: text, coverColor: cover));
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

/// Satır yerindeki metin alanı.
class _LineEditor extends StatefulWidget {
  const _LineEditor({
    required this.initial,
    required this.original,
    required this.cursor,
    required this.style,
    required this.borderColor,
    required this.onDone,
    required this.onCancel,
    super.key,
  });

  final String initial;
  final String original;
  final int cursor;
  final TextStyle style;
  final Color borderColor;
  final ValueChanged<String> onDone;
  final VoidCallback onCancel;

  @override
  State<_LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<_LineEditor> {
  late final _controller = TextEditingController(text: widget.initial)
    ..selection = TextSelection.collapsed(offset: widget.cursor.clamp(0, widget.initial.length));
  final _focus = FocusNode();
  var _closed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _done() {
    if (_closed) return;
    _closed = true;
    _releaseFocus();
    widget.onDone(_controller.text);
  }

  void _cancel() {
    if (_closed) return;
    _closed = true;
    _releaseFocus();
    widget.onCancel();
  }

  /// Odak düzenleyiciye (kısayolların bağlı olduğu düğüme) geri verilir; yoksa alan
  /// kapanınca odak kök kapsama düşer ve Ctrl+Z gibi kısayollar çalışmaz.
  void _releaseFocus() {
    if (_focus.hasFocus) _focus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final changed = widget.initial != widget.original;
    return Focus(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
          _cancel();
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
            onSubmitted: (_) => _done(),
            onTapOutside: (_) => _done(),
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
