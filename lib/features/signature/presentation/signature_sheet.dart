import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/ids.dart';
import '../../../l10n/app_localizations.dart';
import '../../annotate/presentation/annotation_dialogs.dart';
import '../application/signatures_controller.dart';
import '../domain/saved_signature.dart';

/// İmza seçme / oluşturma penceresi. Seçilen imzayı döndürür (iptalde `null`).
Future<SavedSignature?> showSignatureSheet(BuildContext context) {
  return showDialog<SavedSignature>(context: context, builder: (_) => const _SignatureDialog());
}

class _SignatureDialog extends ConsumerStatefulWidget {
  const _SignatureDialog();

  @override
  ConsumerState<_SignatureDialog> createState() => _SignatureDialogState();
}

class _SignatureDialogState extends ConsumerState<_SignatureDialog> {
  bool _drawing = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final saved = ref.watch(signaturesControllerProvider);
    final hasSaved = saved.value?.isNotEmpty ?? false;
    final showPad = _drawing || (saved.hasValue && !hasSaved);

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 200),
            child: showPad
                ? _SignaturePad(onCancel: hasSaved ? () => setState(() => _drawing = false) : null)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(l10n.signatureSaved, style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 12),
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            for (final signature in saved.value ?? const <SavedSignature>[])
                              Card.outlined(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => Navigator.pop(context, signature),
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: SizedBox(height: 64, child: SignaturePreview(signature: signature)),
                                        ),
                                        IconButton(
                                          tooltip: l10n.signatureDelete,
                                          icon: const Icon(Icons.delete_outline),
                                          onPressed: () =>
                                              ref.read(signaturesControllerProvider.notifier).remove(signature.id),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
                          const Spacer(),
                          FilledButton.tonalIcon(
                            onPressed: () => setState(() => _drawing = true),
                            icon: const Icon(Icons.draw_outlined),
                            label: Text(l10n.signatureNew),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// İmza çizim alanı: parmak, fare veya kalem. Kalem basıncı desteklenir (önizlemede).
class _SignaturePad extends ConsumerStatefulWidget {
  const _SignaturePad({this.onCancel});

  final VoidCallback? onCancel;

  @override
  ConsumerState<_SignaturePad> createState() => _SignaturePadState();
}

class _SignaturePadState extends ConsumerState<_SignaturePad> {
  static const double _penWidth = 3;
  final List<List<Offset>> _strokes = [];
  int _color = 0xFF0D1B6E; // koyu mavi mürekkep
  bool _saveForLater = true;

  void _add(Offset p) {
    final stroke = _strokes.last;
    if (stroke.isNotEmpty && (stroke.last - p).distance < 1.2) return;
    setState(() => stroke.add(p));
  }

  Future<void> _use() async {
    final signature = SavedSignature.fromStrokes(
      id: newId('sig'),
      strokes: _strokes,
      penWidth: _penWidth,
      color: _color,
    );
    if (signature == null) return;
    if (_saveForLater) await ref.read(signaturesControllerProvider.notifier).add(signature);
    if (mounted) Navigator.pop(context, signature);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.signatureNew, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(l10n.signatureDrawHint, style: TextStyle(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 12),
        AspectRatio(
          aspectRatio: 2.4,
          child: DecoratedBox(
            decoration: BoxDecoration(
              // İmza her zaman beyaz zeminde çizilir (kâğıt hissi; koyu temada da).
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) => setState(() => _strokes.add([e.localPosition])),
                onPointerMove: (e) => _add(e.localPosition),
                child: CustomPaint(
                  painter: _PadPainter(_strokes, Color(_color), _penWidth),
                  child: Align(
                    alignment: const Alignment(0, 0.6),
                    child: FractionallySizedBox(
                      widthFactor: 0.8,
                      child: Divider(color: Colors.grey.shade400, thickness: 1),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            ColorPaletteRow(
              selected: _color,
              onSelected: (c) => setState(() => _color = c),
            ),
          ],
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _saveForLater,
          onChanged: (v) => setState(() => _saveForLater = v ?? false),
          title: Text(l10n.signatureSaveForLater),
          controlAffinity: ListTileControlAffinity.leading,
        ),
        Row(
          children: [
            TextButton(
              onPressed: widget.onCancel ?? () => Navigator.pop(context),
              child: Text(l10n.actionCancel),
            ),
            const Spacer(),
            TextButton(
              onPressed: _strokes.isEmpty ? null : () => setState(_strokes.clear),
              child: Text(l10n.signatureClear),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: _strokes.isEmpty ? null : _use, child: Text(l10n.signatureUse)),
          ],
        ),
      ],
    );
  }
}

class _PadPainter extends CustomPainter {
  _PadPainter(this.strokes, this.color, this.width);

  final List<List<Offset>> strokes;
  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) => paintStrokes(canvas, strokes, color, width);

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

/// Kayıtlı imzanın küçük önizlemesi.
class SignaturePreview extends StatelessWidget {
  const SignaturePreview({required this.signature, super.key});

  final SavedSignature signature;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: signature.aspectRatio,
      child: DecoratedBox(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)),
        child: CustomPaint(painter: _PreviewPainter(signature)),
      ),
    );
  }
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.signature);

  final SavedSignature signature;

  @override
  void paint(Canvas canvas, Size size) {
    paintStrokes(
      canvas,
      [
        for (final s in signature.strokes) [for (final p in s) Offset(p.dx * size.width, p.dy * size.height)],
      ],
      Color(signature.color),
      signature.strokeWidthRatio * size.height,
    );
  }

  @override
  bool shouldRepaint(covariant _PreviewPainter old) => old.signature != signature;
}

/// Yuvarlak uçlu çizgiler çizer (imza alanı ve önizlemeler).
void paintStrokes(Canvas canvas, List<List<Offset>> strokes, Color color, double width) {
  final paint = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  for (final stroke in strokes) {
    if (stroke.isEmpty) continue;
    if (stroke.length == 1) {
      canvas.drawCircle(stroke.first, width / 2, Paint()..color = color);
      continue;
    }
    final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
    // Noktalar arası yumuşak eğri (orta nokta yöntemi)
    for (var i = 1; i < stroke.length - 1; i++) {
      final mid = (stroke[i] + stroke[i + 1]) / 2;
      path.quadraticBezierTo(stroke[i].dx, stroke[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(stroke.last.dx, stroke.last.dy);
    canvas.drawPath(path, paint);
  }
}
