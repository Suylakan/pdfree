import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/app_localizations.dart';
import '../viewer/viewer_state.dart';

/// "3 / 120" göstergesi. Dokununca "sayfaya git" penceresi açılır.
class PageIndicator extends StatelessWidget {
  const PageIndicator({required this.viewer, required this.pageCount, super.key});

  final ViewerState viewer;
  final int pageCount;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ValueListenableBuilder<int?>(
      valueListenable: viewer.currentPage,
      builder: (context, current, _) => Tooltip(
        message: l10n.viewerGoToPage,
        child: TextButton(
          onPressed: () => _askPage(context),
          child: Text(
            l10n.viewerPageIndicator(current ?? 1, pageCount),
            style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
          ),
        ),
      ),
    );
  }

  Future<void> _askPage(BuildContext context) async {
    final page = await showDialog<int>(
      context: context,
      builder: (_) => _GoToPageDialog(pageCount: pageCount, initial: viewer.currentPage.value ?? 1),
    );
    if (page != null) await viewer.goToPage(page);
  }
}

class _GoToPageDialog extends StatefulWidget {
  const _GoToPageDialog({required this.pageCount, required this.initial});

  final int pageCount;
  final int initial;

  @override
  State<_GoToPageDialog> createState() => _GoToPageDialogState();
}

class _GoToPageDialogState extends State<_GoToPageDialog> {
  late final _controller = TextEditingController(text: '${widget.initial}')
    ..selection = TextSelection(baseOffset: 0, extentOffset: '${widget.initial}'.length);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = int.tryParse(_controller.text.trim());
    if (value == null) return;
    Navigator.of(context).pop(value.clamp(1, widget.pageCount));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.viewerGoToPage),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(border: const OutlineInputBorder(), suffixText: '/ ${widget.pageCount}'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.actionCancel)),
        FilledButton(onPressed: _submit, child: Text(l10n.viewerGoToPage)),
      ],
    );
  }
}
