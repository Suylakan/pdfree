import 'package:material_ui/material_ui.dart';

import '../../../../core/pdf/pdf_engine.dart';
import '../../../../l10n/app_localizations.dart';

/// Şifreli PDF için şifre sorar. İptal edilirse `null` döner.
Future<String?> showPasswordDialog(BuildContext context, PasswordRequest request) {
  if (!context.mounted) return Future.value();
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PasswordDialog(request: request),
  );
}

class PasswordDialog extends StatefulWidget {
  const PasswordDialog({required this.request, super.key});

  final PasswordRequest request;

  @override
  State<PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<PasswordDialog> {
  final _controller = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      icon: const Icon(Icons.lock_outline),
      title: Text(l10n.passwordTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.passwordMessage(widget.request.fileName)),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            obscureText: _obscure,
            enableSuggestions: false,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: l10n.passwordLabel,
              border: const OutlineInputBorder(),
              // Önceki deneme yanlışsa uyar.
              errorText: widget.request.isRetry ? l10n.passwordWrong : null,
              suffixIcon: IconButton(
                tooltip: _obscure ? l10n.passwordShow : l10n.passwordHide,
                icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.actionCancel)),
        FilledButton(onPressed: _submit, child: Text(l10n.actionOpen)),
      ],
    );
  }
}
