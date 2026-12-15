import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/pdf/pdf_password.dart';
import '../../../l10n/app_localizations.dart';
import '../../document/application/document_controller.dart';

/// En kısa şifre uzunluğu (çok kısa şifreler kolay tahmin edilir).
const kMinPasswordLength = 4;

/// Belgeye açılış şifresi koyar / değiştirir. Şifre kaydedince uygulanır (AES-256).
Future<void> protectWithPassword(WidgetRef ref, BuildContext context) async {
  // Diyalog açıkken yerleşim değişirse (telefonu çevirme) bu menünün bağlamı kaybolur:
  // denetleyici ve bildirim alanı ÖNCEDEN alınır, şifre yine de uygulanır.
  final controller = ref.read(documentControllerProvider.notifier);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final message = AppLocalizations.of(context).securitySet;
  final password = await showDialog<String>(context: context, builder: (_) => const _ProtectDialog());
  if (password == null) return;
  controller.setPassword(password);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
}

/// Şifreyi kaldırır: kaydedilen dosya şifresiz olur.
void removePassword(WidgetRef ref, BuildContext context) {
  ref.read(documentControllerProvider.notifier).setPassword(null);
  _toast(context, AppLocalizations.of(context).securityRemoved);
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
}

class _ProtectDialog extends StatefulWidget {
  const _ProtectDialog();

  @override
  State<_ProtectDialog> createState() => _ProtectDialogState();
}

class _ProtectDialogState extends State<_ProtectDialog> {
  final _form = GlobalKey<FormState>();
  final _first = TextEditingController();
  final _second = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState?.validate() ?? false) Navigator.pop(context, _first.text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: const Icon(Icons.lock_outline),
      title: Text(l10n.securityTitle),
      content: SizedBox(
        width: 360,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.securityMessage, style: TextStyle(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 16),
              TextFormField(
                controller: _first,
                autofocus: true,
                obscureText: _obscure,
                decoration: InputDecoration(
                  labelText: l10n.securityPassword,
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: l10n.passwordShow,
                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
                validator: (value) {
                  final text = value ?? '';
                  if (normalizePdfPassword(text).length < kMinPasswordLength) return l10n.securityTooShort;
                  // PDF 2.0 şifreleri en fazla 127 bayt (Türkçe harfler 2 bayt sayılır).
                  if (!fitsPdfPasswordLimit(text)) return l10n.securityTooLong;
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _second,
                obscureText: _obscure,
                decoration: InputDecoration(labelText: l10n.securityConfirm, border: const OutlineInputBorder()),
                validator: (value) => value != _first.text ? l10n.securityMismatch : null,
                onFieldSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(onPressed: _submit, child: Text(l10n.actionApply)),
      ],
    );
  }
}
