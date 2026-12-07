import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../core/errors/app_failure.dart';
import '../../../core/files/safe_file_writer.dart';
import '../../../l10n/app_localizations.dart';
import '../application/document_controller.dart';

/// Mobilde orijinal dosyanın üzerine yazılamaz (dosya seçici bir kopya verir);
/// bu yüzden "Kaydet" mobilde her zaman "Farklı kaydet" gibi davranır.
bool get _isMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// "Kaydet" (Ctrl+S). Masaüstünde orijinalin üzerine yazmadan ÖNCE onay ister.
/// Başarılıysa `true`.
Future<bool> saveDocument(WidgetRef ref, BuildContext context) async {
  final controller = ref.read(documentControllerProvider.notifier);
  final session = controller.session;
  if (session == null) return false;
  if (_isMobile) return saveDocumentAs(ref, context);

  final choice = await showDialog<_OverwriteChoice>(
    context: context,
    builder: (context) => _OverwriteDialog(fileName: session.primary.fileName, wasEncrypted: session.primary.isEncrypted),
  );
  if (choice == null || !context.mounted) return false;
  if (choice == _OverwriteChoice.saveCopy) return saveDocumentAs(ref, context);

  final failure = await controller.saveOverwrite();
  if (!context.mounted) return failure == null;
  _report(context, failure, success: AppLocalizations.of(context).savedMessage);
  return failure == null;
}

/// "Farklı kaydet" (Ctrl+Shift+S): sistem kaydetme penceresiyle yeni bir dosyaya kaydeder.
Future<bool> saveDocumentAs(WidgetRef ref, BuildContext context) async {
  final controller = ref.read(documentControllerProvider.notifier);
  final session = controller.session;
  if (session == null) return false;
  final suggested = _isMobile ? session.primary.fileName : _copyName(session.primary.fileName);

  final uri = await _exportAndSave(ref, context, fileName: suggested);
  if (uri == null || !context.mounted) return false;

  // Masaüstünde yeni dosyayla çalışmaya devam et; mobilde yalnızca "kaydedildi" say.
  if (!_isMobile && uri.scheme == 'file') {
    final failure = await controller.open(uri.toFilePath(), promptPassword: (_) async => null);
    if (!context.mounted) return failure == null;
    _report(context, failure, success: AppLocalizations.of(context).savedMessage);
    return failure == null;
  }
  controller.markSaved();
  _report(context, null, success: AppLocalizations.of(context).savedMessage);
  return true;
}

/// Seçili sayfaları (üzerlerindeki içeriklerle) yeni bir PDF olarak kaydeder.
Future<void> extractPages(WidgetRef ref, BuildContext context, Set<String> pageIds) async {
  final session = ref.read(documentControllerProvider.notifier).session;
  if (session == null || pageIds.isEmpty) return;
  final base = p.basenameWithoutExtension(session.primary.fileName);
  final uri = await _exportAndSave(ref, context, fileName: '$base (sayfalar).pdf', pageIds: pageIds);
  if (uri == null || !context.mounted) return;
  final name = uri.pathSegments.isEmpty ? '' : Uri.decodeComponent(uri.pathSegments.last);
  _report(context, null, success: AppLocalizations.of(context).exportedMessage(name));
}

/// Geçici dosyaya dışa aktarır, sistem kaydetme penceresiyle hedefe yazar.
Future<Uri?> _exportAndSave(
  WidgetRef ref,
  BuildContext context, {
  required String fileName,
  Set<String>? pageIds,
}) async {
  final controller = ref.read(documentControllerProvider.notifier);
  final l10n = AppLocalizations.of(context);
  String? temp;
  try {
    final exported = await _withProgress<String>(
      context,
      l10n.savingDocument,
      controller.exportToTemp(nearPath: p.join(Directory.systemTemp.path, fileName), pageIds: pageIds),
    );
    temp = exported;
    final file = File(exported);
    // Büyük dosyalar belleğe alınmadan parça parça yazılır (destekleniyorsa).
    if (FilePicker.supportsSaveFileFromStream) {
      return await FilePicker.saveFileFromStream(
        fileName: fileName,
        data: file.openRead().map(Uint8List.fromList),
        mimeType: 'application/pdf',
      );
    }
    return await FilePicker.saveFile(fileName: fileName, bytes: await file.readAsBytes(), mimeType: 'application/pdf');
  } catch (error) {
    if (context.mounted) _report(context, SaveFailedFailure(error, fileLocked: error is FileSystemException));
    return null;
  } finally {
    if (temp != null) await SafeFileWriter.discard(temp);
  }
}

/// Kaydedilmemiş değişiklik varsa sorar. Devam edilebilirse `true`
/// (kaydedildi ya da "Kaydetme" seçildi), iptal edilirse `false`.
Future<bool> confirmUnsavedChanges(WidgetRef ref, BuildContext context) async {
  final state = ref.read(documentControllerProvider);
  final session = state.session;
  if (session == null || !state.isDirty) return true;
  final l10n = AppLocalizations.of(context);
  final choice = await showDialog<_UnsavedChoice>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.save_outlined),
      title: Text(l10n.unsavedTitle),
      content: Text(l10n.unsavedMessage(session.primary.fileName)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        TextButton(onPressed: () => Navigator.pop(context, _UnsavedChoice.discard), child: Text(l10n.actionDontSave)),
        FilledButton(onPressed: () => Navigator.pop(context, _UnsavedChoice.save), child: Text(l10n.actionSave)),
      ],
    ),
  );
  if (choice == null || !context.mounted) return false;
  if (choice == _UnsavedChoice.discard) return true;
  return saveDocument(ref, context);
}

enum _UnsavedChoice { save, discard }

enum _OverwriteChoice { overwrite, saveCopy }

class _OverwriteDialog extends StatelessWidget {
  const _OverwriteDialog({required this.fileName, required this.wasEncrypted});

  final String fileName;
  final bool wasEncrypted;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: const Icon(Icons.warning_amber_rounded),
      title: Text(l10n.saveOverwriteTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.saveOverwriteMessage(fileName)),
          if (wasEncrypted) ...[
            const SizedBox(height: 12),
            Text(l10n.saveEncryptedWarning, style: TextStyle(color: scheme.error)),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        TextButton(
          onPressed: () => Navigator.pop(context, _OverwriteChoice.saveCopy),
          child: Text(l10n.actionSaveCopy),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _OverwriteChoice.overwrite),
          child: Text(l10n.actionOverwrite),
        ),
      ],
    );
  }
}

String _copyName(String fileName) {
  final base = p.basenameWithoutExtension(fileName);
  return '$base (düzenlendi).pdf';
}

void _report(BuildContext context, AppFailure? failure, {String? success}) {
  final l10n = AppLocalizations.of(context);
  final message = switch (failure) {
    null => success,
    SaveFailedFailure(fileLocked: true) => l10n.saveFailedLocked,
    SaveFailedFailure() => l10n.saveFailed,
    FileNotFoundFailure() => l10n.homeFileMissing,
    _ => l10n.saveFailed,
  };
  if (message == null) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
}

/// Uzun işlemlerde engelleyici ilerleme penceresi.
Future<T> _withProgress<T>(BuildContext context, String message, Future<T> task) async {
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
        child: AlertDialog(
          content: Row(
            children: [
              const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3)),
              const SizedBox(width: 16),
              Expanded(child: Text(message)),
            ],
          ),
        ),
      ),
    );
  });
  try {
    return await task;
  } finally {
    if (shown) {
      navigator.pop();
    } else {
      shown = true; // gecikmeli pencere hiç açılmasın
    }
  }
}
