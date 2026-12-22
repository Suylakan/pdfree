import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';

/// [task] sürerken engelleyici ilerleme penceresi. Pencere yalnızca iş 250 ms'den uzun
/// sürerse açılır (kısa işlerde titreme olmasın).
///
/// [message] ve [progress] (0..1; null = belirsiz) canlı güncellenir; [cancelled] verilirse
/// "İptal" düğmesi de olur.
Future<T> runWithProgressDialog<T>(
  BuildContext context, {
  required ValueListenable<String> message,
  required ValueListenable<double?>? progress,
  ValueNotifier<bool>? cancelled,
  required Future<T> Function() task,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  DialogRoute<void>? route;
  final timer = Timer(const Duration(milliseconds: 250), () {
    if (!context.mounted || !navigator.mounted) return;
    route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (_) => PopScope(
        canPop: false,
        child: _ProgressDialog(message: message, progress: progress, cancelled: cancelled),
      ),
    );
    navigator.push(route!);
  });
  try {
    return await task();
  } finally {
    timer.cancel();
    // En üstteki değil, KENDİ penceremiz kapanır: üstüne başka pencere (ör. "kaydedilmemiş
    // değişiklikler" sorusu) açılmış olabilir.
    final shown = route;
    if (shown != null && shown.isActive && navigator.mounted) {
      shown.isCurrent ? navigator.pop() : navigator.removeRoute(shown);
    }
  }
}

class _ProgressDialog extends StatelessWidget {
  const _ProgressDialog({required this.message, required this.progress, required this.cancelled});

  final ValueListenable<String> message;
  final ValueListenable<double?>? progress;
  final ValueNotifier<bool>? cancelled;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final progress = this.progress;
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
          if (progress != null)
            ValueListenableBuilder<double?>(
              valueListenable: progress,
              builder: (context, value, _) => value == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: LinearProgressIndicator(value: value.clamp(0.0, 1.0)),
                    ),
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
