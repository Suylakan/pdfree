import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../core/errors/app_failure.dart';
import '../../../core/pdf/pdf_engine.dart' show SourceChangedException, TextEditMismatchException, TextEditGlyphException, TextEditUnsupportedException;
import '../../../core/utils/format.dart';
import '../../../l10n/app_localizations.dart';
import '../application/document_controller.dart';
import '../domain/edit_session.dart';

/// Mobilde orijinal dosyanın üzerine yazılamaz (dosya seçici bir kopya verir);
/// bu yüzden "Kaydet" mobilde her zaman "Farklı kaydet" gibi davranır.
bool get _isMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// Masaüstü kaydetme pencereleri uygulama penceresine bağlı (modal) açılır:
/// pencere açıkken belge değiştirilemez.
const _windowsOptions = WindowsOptions(lockParentWindow: true);
const _linuxOptions = LinuxOptions(lockParentWindow: true);

/// Kaydetme / birleştirme sürüyor mu? Sürüyorsa yenisi başlatılmaz.
bool _isBusy(WidgetRef ref) => ref.read(documentControllerProvider).busy != null;

/// "Kaydet" (Ctrl+S). Masaüstünde orijinalin üzerine yazmadan ÖNCE onay ister.
/// Başarılıysa `true`.
Future<bool> saveDocument(WidgetRef ref, BuildContext context) async {
  final controller = ref.read(documentControllerProvider.notifier);
  final session = controller.session;
  if (session == null || _isBusy(ref)) return false;
  // Mobilde ve hiç kaydedilmemiş (taranan / resimlerden) belgede: yeni dosya seç.
  if (_isMobile || controller.isUntitled) return saveDocumentAs(ref, context);

  final choice = await showDialog<_OverwriteChoice>(
    context: context,
    builder: (context) =>
        _OverwriteDialog(fileName: session.primary.fileName, wasEncrypted: _hasEncryptedSource(session)),
  );
  if (choice == null || !context.mounted) return false;
  // Şifre uyarısı bu pencerede zaten gösterildi.
  if (choice == _OverwriteChoice.saveCopy) return _saveAs(ref, context, encryptionConfirmed: true);

  final failure = await controller.saveOverwrite();
  if (!context.mounted) return failure == null;
  _report(context, failure, success: AppLocalizations.of(context).savedMessage);
  return failure == null;
}

/// "Farklı kaydet" (Ctrl+Shift+S): sistem kaydetme penceresiyle yeni bir dosyaya kaydeder.
Future<bool> saveDocumentAs(WidgetRef ref, BuildContext context) => _saveAs(ref, context);

Future<bool> _saveAs(WidgetRef ref, BuildContext context, {bool encryptionConfirmed = false}) async {
  final controller = ref.read(documentControllerProvider.notifier);
  final session = controller.session;
  if (session == null || _isBusy(ref)) return false;
  final l10n = AppLocalizations.of(context);
  if (!encryptionConfirmed && _hasEncryptedSource(session)) {
    if (!await _confirmUnprotectedSave(context) || !context.mounted) return false;
  }
  final suggested = _isMobile || controller.isUntitled ? session.primary.fileName : _copyName(session.primary.fileName);

  final saved = await _exportAndSave(ref, context, fileName: suggested);
  if (saved == null) return false;
  final (uri, exported) = saved;

  // Yalnızca kaydedilen sürüm hâlâ açıksa onunla devam et; arada belge
  // değiştiyse (ya da başka belgeye geçildiyse) mevcut oturuma dokunma.
  if (identical(controller.session, exported)) {
    // Masaüstünde yeni dosyayla çalışmaya devam et; mobilde yalnızca "kaydedildi" say.
    if (!_isMobile && uri.scheme == 'file') {
      final failure = await controller.switchToSaved(uri.toFilePath(), exported);
      if (context.mounted) _report(context, failure, success: l10n.savedMessage);
      return failure == null;
    }
    controller.markSaved();
  }
  if (context.mounted) _report(context, null, success: l10n.savedMessage);
  return true;
}

/// Seçili sayfaları (üzerlerindeki içeriklerle) yeni bir PDF olarak kaydeder.
Future<void> extractPages(WidgetRef ref, BuildContext context, Set<String> pageIds) async {
  final session = ref.read(documentControllerProvider.notifier).session;
  if (session == null || pageIds.isEmpty || _isBusy(ref)) return;
  if (_hasEncryptedSource(session, pageIds: pageIds)) {
    if (!await _confirmUnprotectedSave(context) || !context.mounted) return;
  }
  final base = p.basenameWithoutExtension(session.primary.fileName);
  final fileName = '$base (sayfalar).pdf';
  final saved = await _exportAndSave(ref, context, fileName: fileName, pageIds: pageIds);
  if (saved == null || !context.mounted) return;
  _report(context, null, success: AppLocalizations.of(context).exportedMessage(displayNameOf(saved.$1, fileName)));
}

/// Kaydedilen dosyanın kullanıcıya gösterilecek adı.
///
/// [Uri.pathSegments] zaten çözülmüştür; tekrar çözmek "%" içeren adlarda hata verir.
String displayNameOf(Uri uri, String fallback) {
  if (uri.scheme == 'file') {
    final name = p.basename(uri.toFilePath());
    return name.isEmpty ? fallback : name;
  }
  // content://…/document/primary:Download/ad.pdf → "ad.pdf"
  var name = uri.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? '';
  final slash = name.lastIndexOf('/');
  if (slash >= 0) {
    name = name.substring(slash + 1);
  } else {
    final colon = name.indexOf(':');
    if (colon >= 0) name = name.substring(colon + 1);
  }
  // Ad içermeyen adreslerde (ör. content://media/…/1234) önerilen adı göster.
  return name.contains('.') ? name : fallback;
}

/// Kaydedilecek sayfalardan biri şifreli bir dosyadan geliyor ama çıktı şifresiz mi?
/// (Belgeye şifre konmuşsa çıktı AES-256 ile korunur; uyarı gerekmez.)
bool _hasEncryptedSource(EditSession session, {Set<String>? pageIds}) {
  if (session.isProtected) return false;
  if (pageIds == null) return session.sources.values.any((s) => s.isEncrypted);
  return session.pages
      .where((page) => pageIds.contains(page.id))
      .any((page) => session.sources[page.sourceId]?.isEncrypted ?? false);
}

/// "Kaydedilen dosya şifresiz olacak" onayı. Devam edilecekse `true`.
Future<bool> _confirmUnprotectedSave(BuildContext context) async {
  final l10n = AppLocalizations.of(context);
  final proceed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.lock_open_outlined),
      title: Text(l10n.passwordTitle),
      content: Text(l10n.saveEncryptedWarning),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.actionCancel)),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.actionSave)),
      ],
    ),
  );
  return proceed ?? false;
}

/// Geçici dosyaya dışa aktarır, sistem kaydetme penceresiyle hedefe yazar.
///
/// Tamamı TEK kaydetme işlemi olarak çalışır: bu sırada belge değiştirilemez.
/// Kaydedildiyse hedef adres ile dışa aktarılan oturumu döndürür.
Future<(Uri, EditSession)?> _exportAndSave(
  WidgetRef ref,
  BuildContext context, {
  required String fileName,
  Set<String>? pageIds,
}) {
  final controller = ref.read(documentControllerProvider.notifier);
  final l10n = AppLocalizations.of(context);
  return controller.runExclusiveSave(() async {
    final exported = controller.session;
    if (exported == null) return null;
    Directory? staging;
    try {
      // Geçici dosya yalnızca bu kullanıcının erişebildiği özel bir klasörde hazırlanır
      // (Linux'ta /tmp herkese açıktır; şifresi çözülmüş içerik orada beklememeli).
      staging = await Directory.systemTemp.createTemp('pdfree-');
      if (!context.mounted) return null;
      final temp = await _withProgress<String>(
        context,
        l10n.savingDocument,
        controller.exportToTemp(nearPath: p.join(staging.path, fileName), pageIds: pageIds),
      );
      final uri = await saveFileWithPicker(path: temp, fileName: fileName);
      return uri == null ? null : (uri, exported);
    } on FileTooLargeToSaveException catch (error) {
      if (context.mounted) showMessage(context, l10n.fileTooLargeToSave(formatBytes(error.size)));
      return null;
    } catch (error) {
      if (context.mounted) _report(context, SaveFailedFailure(error, fileLocked: error is FileSystemException));
      return null;
    } finally {
      if (staging != null) await _deleteQuietly(staging);
    }
  });
}

/// Hazır bir dosyayı ([path]) sistem kaydetme penceresiyle kullanıcının seçtiği yere yazar.
/// İptal edilirse `null`. Büyük dosyalar belleğe alınmadan parça parça yazılır (destekleniyorsa).
Future<Uri?> saveFileWithPicker({
  required String path,
  required String fileName,
  String mimeType = 'application/pdf',
}) async {
  final file = File(path);
  final size = await file.length();
  if (FilePicker.supportsSaveFileFromStream) {
    return FilePicker.saveFileFromStream(
      fileName: fileName,
      data: file.openRead().map(Uint8List.fromList),
      mimeType: mimeType,
      windowsOptions: _windowsOptions,
      linuxOptions: _linuxOptions,
    );
  }
  // Bu platformda (iOS) veri tek parça belleğe alınıp kanala kopyalanır: çok büyük
  // dosya uygulamayı çökertir ve kaydedilmemiş düzenlemeler kaybolurdu.
  if (size > kMaxInMemorySaveBytes) throw FileTooLargeToSaveException(size);
  return FilePicker.saveFile(
    fileName: fileName,
    bytes: await file.readAsBytes(),
    mimeType: mimeType,
    windowsOptions: _windowsOptions,
    linuxOptions: _linuxOptions,
  );
}

/// Akışla yazılamayan platformlarda sistem penceresine verilebilecek en büyük dosya.
const kMaxInMemorySaveBytes = 300 * 1024 * 1024;

/// Dosya bu platformda tek seferde kaydedilemeyecek kadar büyük.
class FileTooLargeToSaveException implements Exception {
  const FileTooLargeToSaveException(this.size);

  final int size;

  @override
  String toString() => 'FileTooLargeToSaveException($size)';
}

/// Kısa bilgi mesajı (alt çubuk).
void showMessage(BuildContext context, String message, {Duration duration = const Duration(seconds: 4)}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating, duration: duration));
}

Future<void> _deleteQuietly(Directory dir) async {
  try {
    if (await dir.exists()) await dir.delete(recursive: true);
  } on FileSystemException {
    // Silinemezse sorun değil; klasör yalnızca bu kullanıcıya açıktır.
  }
}

/// Kaydedilmemiş değişiklik varsa sorar. Devam edilebilirse `true`
/// (kaydedildi ya da "Kaydetme" seçildi), iptal edilirse `false`.
///
/// Bir kaydetme zaten sürüyorsa ikincisini başlatmaz: bitmesini bekler ve
/// sonucuna göre yeniden değerlendirir.
Future<bool> confirmUnsavedChanges(WidgetRef ref, BuildContext context) async {
  final controller = ref.read(documentControllerProvider.notifier);
  if (controller.isSaving) {
    await controller.waitForSave();
    if (!context.mounted) return false;
  }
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

  /// Belgedeki kaynaklardan herhangi biri (birleştirilenler dahil) şifreli mi?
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
    // Belge geri yüklenemedi; düzenlemeler görünür bir kurtarma dosyasında.
    SaveFailedFailure(cause: RecoveredCopy(:final path)) => l10n.saveRecovered(path),
    SaveFailedFailure(cause: SourceChangedException()) => l10n.saveSourceChanged,
    SaveFailedFailure(cause: TextEditMismatchException()) => l10n.saveTextEditMismatch,
    SaveFailedFailure(cause: TextEditUnsupportedException(:final pageIndex)) =>
      l10n.saveTextEditUnsupported(pageIndex + 1),
    SaveFailedFailure(cause: TextEditGlyphException()) => l10n.saveTextEditGlyph,
    SaveFailedFailure(fileLocked: true) => l10n.saveFailedLocked,
    SaveFailedFailure() => l10n.saveFailed,
    FileNotFoundFailure() => l10n.homeFileMissing,
    _ => l10n.saveFailed,
  };
  if (message == null) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: failure is SaveFailedFailure && failure.cause is RecoveredCopy
            ? const Duration(seconds: 10)
            : const Duration(milliseconds: 4000),
      ),
    );
}

/// Uzun işlemlerde engelleyici ilerleme penceresi; [task]'a verilen bildiriciye 0..1
/// değer yazılırsa yüzdeli çubuk da gösterilir.
///
/// Pencere yalnızca iş 250 ms'den uzun sürerse açılır (kısa işlerde titreme olmasın).
Future<T> runWithProgress<T>(
  BuildContext context,
  String message,
  Future<T> Function(ValueNotifier<double?> progress) task,
) async {
  final progress = ValueNotifier<double?>(null);
  try {
    return await _withProgress(context, message, task(progress), progress: progress);
  } finally {
    progress.dispose();
  }
}

/// Uzun işlemlerde engelleyici ilerleme penceresi.
Future<T> _withProgress<T>(
  BuildContext context,
  String message,
  Future<T> task, {
  ValueListenable<double?>? progress,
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
        child: AlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3)),
                  const SizedBox(width: 16),
                  Expanded(child: Text(message)),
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
