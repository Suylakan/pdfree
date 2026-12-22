import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../../document/application/embedded_font.dart';
import '../../document/presentation/widgets/supported_characters.dart';
import '../application/editor_tools.dart';

/// Not metnini sorar. İptalde `null`.
Future<String?> showNoteDialog(BuildContext context, {String initial = ''}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _TextEntryDialog(
      title: AppLocalizations.of(context).noteTitle,
      hint: AppLocalizations.of(context).noteHint,
      initial: initial,
    ),
  );
}

/// Metin kutusu içeriği ve biçimi.
typedef TextBoxInput = ({String text, double fontSize, int color});

/// Metin kutusunu oluşturma / düzenleme penceresi.
Future<TextBoxInput?> showTextBoxDialog(
  BuildContext context, {
  String initial = '',
  required double fontSize,
  required int color,
}) {
  return showDialog<TextBoxInput>(
    context: context,
    builder: (context) => _TextBoxDialog(initial: initial, fontSize: fontSize, color: color),
  );
}

class _TextEntryDialog extends StatefulWidget {
  const _TextEntryDialog({required this.title, required this.hint, required this.initial});

  final String title;
  final String hint;
  final String initial;

  @override
  State<_TextEntryDialog> createState() => _TextEntryDialogState();
}

class _TextEntryDialogState extends State<_TextEntryDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: _controller,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          decoration: InputDecoration(hintText: widget.hint, border: const OutlineInputBorder()),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(onPressed: () => Navigator.pop(context, _controller.text.trim()), child: Text(l10n.actionDone)),
      ],
    );
  }
}

class _TextBoxDialog extends ConsumerStatefulWidget {
  const _TextBoxDialog({required this.initial, required this.fontSize, required this.color});

  final String initial;
  final double fontSize;
  final int color;

  @override
  ConsumerState<_TextBoxDialog> createState() => _TextBoxDialogState();
}

class _TextBoxDialogState extends ConsumerState<_TextBoxDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  late double _fontSize = widget.fontSize;
  late int _color = widget.color;

  /// Son girilenlerden, gömülü fontta olmadığı için alınmayan karakterler.
  String? _rejected;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final coverage = ref.watch(embeddedFontCoverageProvider).value;
    final rejected = _rejected;
    return AlertDialog(
      title: Text(l10n.textTitle),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              minLines: 2,
              maxLines: 8,
              style: TextStyle(fontFamily: 'NotoSans', fontSize: _fontSize.clamp(12, 24), color: Color(_color)),
              // Fontta olmayan karakter (ör. emoji) dosyaya kutu olarak yazılırdı.
              inputFormatters: [
                SupportedCharacters(
                  (rune) => coverage?.has(rune) ?? true,
                  (characters) => setState(() => _rejected = characters),
                  multiline: true,
                ),
              ],
              decoration: InputDecoration(
                hintText: l10n.textHint,
                border: const OutlineInputBorder(),
                errorText: rejected == null ? null : l10n.editTextUnsupported(rejected),
                errorMaxLines: 3,
              ),
            ),
            const SizedBox(height: 16),
            Text(l10n.toolFontSize, style: Theme.of(context).textTheme.labelLarge),
            Wrap(
              spacing: 6,
              children: [
                for (final size in ToolSettings.fontSizes)
                  ChoiceChip(
                    label: Text(size.toStringAsFixed(0)),
                    selected: _fontSize == size,
                    onSelected: (_) => setState(() => _fontSize = size),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(l10n.toolColor, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            ColorPaletteRow(selected: _color, onSelected: (c) => setState(() => _color = c)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(
          onPressed: () {
            final text = _controller.text.trimRight();
            Navigator.pop(context, text.isEmpty ? null : (text: text, fontSize: _fontSize, color: _color));
          },
          child: Text(l10n.actionDone),
        ),
      ],
    );
  }
}

/// Renk seçici satırı (araç seçeneklerinde ve metin penceresinde kullanılır).
class ColorPaletteRow extends StatelessWidget {
  const ColorPaletteRow({required this.selected, required this.onSelected, super.key});

  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final color in ToolSettings.palette)
          Semantics(
            button: true,
            selected: color == selected,
            child: InkWell(
              onTap: () => onSelected(color),
              customBorder: const CircleBorder(),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: Color(color),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: color == selected ? scheme.primary : scheme.outlineVariant,
                    width: color == selected ? 3 : 1,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
