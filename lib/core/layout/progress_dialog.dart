import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';

/// Sayfa sayaçlı engelleyici ilerleme penceresi: [runWithProgress] gibi (250 ms sonra
/// açılır) ama metni canlı güncellenir; [cancelled] verilirse "İptal" düğmesi de olur.
Future<T> runWithCancellableProgress<T>(
  BuildContext context, {
  required ValueListenable<String> message,
  required ValueListenable<double?> progress,
  required ValueNotifier<bool>? cancelled,
  required Future<T> Function() task,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  var shown = false;
  Future<void>.delayed(const Duration(milliseconds: 250), () {
    if (shown || !context.mounted) return;
    shown = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: _PageProgressDialog(message: message, progress: progress, cancelled: cancelled),
      ),
    );
  });
  try {
    return await task();
  } finally {
    if (shown) {
      navigator.pop();
    } else {
      shown = true; // gecikmeli pencere hiç açılmasın
    }
  }
}

class _PageProgressDialog extends StatelessWidget {
  const _PageProgressDialog({required this.message, required this.progress, required this.cancelled});

  final ValueListenable<String> message;
  final ValueListenable<double?> progress;
  final ValueNotifier<bool>? cancelled;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cancel = cancelled;
    return AlertDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3)),
              const SizedBox(width: 16),
              Expanded(
                child: ValueListenableBuilder<String>(
                  valueListenable: message,
                  builder: (context, text, _) => Text(text),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ValueListenableBuilder<double?>(
            valueListenable: progress,
            builder: (context, value, _) => LinearProgressIndicator(value: value?.clamp(0.0, 1.0)),
          ),
        ],
      ),
      actions: cancel == null
          ? null
          : [
              ValueListenableBuilder<bool>(
                valueListenable: cancel,
                builder: (context, stopping, _) => TextButton(
                  onPressed: stopping ? null : () => cancel.value = true,
                  child: Text(l10n.actionCancel),
                ),
              ),
            ],
    );
  }
}
