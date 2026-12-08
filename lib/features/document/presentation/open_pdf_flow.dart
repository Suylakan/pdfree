import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/files/file_picker_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../home/application/recent_files_controller.dart';
import '../application/document_controller.dart';
import 'save_flow.dart';
import 'widgets/password_dialog.dart';

/// Aynı anda iki açma işlemi başlamasın (ör. butona çift tıklama + Ctrl+O).
bool _opening = false;

/// Ortak "PDF aç" akışı: ana ekran butonu, son dosyalar, sürükle-bırak ve Ctrl+O kullanır.
///
/// [path] verilmezse sistem dosya seçicisi açılır.
Future<void> openPdf(WidgetRef ref, BuildContext context, {String? path, bool fromRecent = false}) async {
  if (_opening) return;
  _opening = true;
  try {
    // Açık belgede kaydedilmemiş değişiklik varsa önce sor (kaydetme sürüyorsa bitmesini bekler).
    if (!await confirmUnsavedChanges(ref, context) || !context.mounted) return;
    var picked = path;
    if (picked == null) {
      try {
        picked = await ref.read(filePickerServiceProvider).pickPdf();
      } catch (error) {
        // Dosya seçici açılamadı (ör. izin / portal hatası): sessizce kaybolmasın.
        if (context.mounted) _showFailure(ref, context, OpenFailedFailure(error), path: '', fromRecent: false);
        return;
      }
    }
    if (picked == null || !context.mounted) return;

    final failure = await _withProgress(
      context,
      ref.read(documentControllerProvider.notifier).open(
        picked,
        promptPassword: (request) => showPasswordDialog(context, request),
      ),
    );
    if (!context.mounted) return;

    if (failure == null) {
      final router = GoRouter.of(context);
      // Ana ekrandan açıldıysa düzenleyiciyi üstüne koy (Geri = ana ekran).
      if (router.state.matchedLocation != AppRoutes.editor) router.push(AppRoutes.editor);
      return;
    }
    _showFailure(ref, context, failure, path: picked, fromRecent: fromRecent);
  } finally {
    _opening = false;
  }
}

/// Belge açılırken kısa bir yükleme göstergesi (yalnızca 300 ms'den uzun sürerse).
Future<T> _withProgress<T>(BuildContext context, Future<T> task) async {
  var finished = false;
  OverlayEntry? entry;
  Future<void>.delayed(const Duration(milliseconds: 300), () {
    if (finished || !context.mounted) return;
    entry = OverlayEntry(builder: (_) => const _OpeningOverlay());
    Overlay.of(context, rootOverlay: true).insert(entry!);
  });
  try {
    return await task;
  } finally {
    finished = true;
    entry?.remove();
  }
}

void _showFailure(WidgetRef ref, BuildContext context, AppFailure failure, {required String path, required bool fromRecent}) {
  final l10n = AppLocalizations.of(context);
  final message = switch (failure) {
    PasswordCancelledFailure() => null, // Kullanıcı vazgeçti: mesaj gerekmez.
    FileNotFoundFailure() => l10n.homeFileMissing,
    NotAPdfFailure() => l10n.errorNotPdf,
    OpenFailedFailure() || SaveFailedFailure() => l10n.errorOpenFailed,
  };
  if (message == null) return;

  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        // Son açılanlardaki dosya artık yoksa listeden kaldırmayı öner.
        action: fromRecent && failure is FileNotFoundFailure
            ? SnackBarAction(
                label: l10n.homeRemoveRecent,
                onPressed: () => ref.read(recentFilesControllerProvider.notifier).remove(path),
              )
            : null,
      ),
    );
}

class _OpeningOverlay extends StatelessWidget {
  const _OpeningOverlay();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.scrim.withValues(alpha: 0.24),
      child: Center(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3)),
                const SizedBox(width: 16),
                Text(l10n.openingDocument),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
