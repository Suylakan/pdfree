import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../core/files/safe_file_writer.dart';
import '../../../core/layout/adaptive_panel.dart';
import '../../../core/utils/format.dart';
import '../../../l10n/app_localizations.dart';
import '../../document/application/document_controller.dart';
import '../../document/presentation/save_flow.dart';
import '../application/export_images_settings.dart';
import '../application/page_image_export.dart';

/// Telefonda dosyalar sistem kaydetme penceresiyle (tek resim ya da ZIP) verilir;
/// masaüstünde çok sayfa doğrudan seçilen klasöre yazılır.
bool get _isMobile => debugExportImagesAsMobile ?? (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

/// Testlerde mobil teslimi (ZIP) masaüstünde denemek için. `null` = gerçek platform.
@visibleForTesting
bool? debugExportImagesAsMobile;

/// Aynı anda kodlanan sayfa sayısı: telefonda bellek için 1, masaüstünde 2.
int get _parallelism => _isMobile ? 1 : 2;

/// "Sayfaları resim olarak kaydet" (düzenleyici menüsünden). [currentPage] 1 tabanlıdır.
///
/// Akış: seçenekler → (masaüstünde çok sayfa için önce klasör) → belge geçici
/// PDF'e yazılır → her sayfa çizilip arka planda PNG/JPEG'e kodlanır ve hemen
/// diske yazılır → teslim. Belge bu sırada değiştirilemez; orijinale dokunulmaz.
Future<void> exportPagesAsImages(WidgetRef ref, BuildContext context, {required int currentPage}) async {
  final controller = ref.read(documentControllerProvider.notifier);
  final session = controller.session;
  if (session == null || ref.read(documentControllerProvider).busy != null) return;
  final pageCount = session.pageCount;
  final page = currentPage.clamp(1, pageCount);
  final remembered = ref.read(exportImagesSettingsProvider);

  final settings = await showAdaptivePanel<ExportImagesSettings>(
    context,
    builder: (context, asSheet) =>
        _ExportOptionsPanel(asSheet: asSheet, initial: remembered, pageCount: pageCount, currentPage: page),
  );
  if (settings == null || !context.mounted) return;
  ref.read(exportImagesSettingsProvider.notifier).remember(settings);

  // Masaüstünde birden çok sayfa: klasör uzun işten ÖNCE sorulur (vazgeçmek bedava).
  Directory? folder;
  if (settings.allPages && pageCount > 1 && !_isMobile) {
    final l10n = AppLocalizations.of(context);
    try {
      final uri = await FilePicker.pickDirectory(
        dialogTitle: l10n.exportImagesTitle,
        windowsOptions: const WindowsOptions(lockParentWindow: true),
        linuxOptions: const LinuxOptions(lockParentWindow: true),
      );
      if (uri == null || !context.mounted) return;
      folder = Directory(uri.toFilePath());
    } catch (error) {
      debugPrint('Klasör seçilemedi: $error');
      if (context.mounted) showMessage(context, l10n.exportImagesFailed);
      return;
    }
  }

  await controller.runExclusiveSave<void>(
    () => _export(controller, context, settings: settings, currentPage: page, folder: folder),
  );
}

/// Dışa aktarmanın kendisi; [DocumentController.runExclusiveSave] içinde çalışır.
Future<void> _export(
  DocumentController controller,
  BuildContext context, {
  required ExportImagesSettings settings,
  required int currentPage,
  required Directory? folder,
}) async {
  final session = controller.session;
  if (session == null || !context.mounted) return;
  final l10n = AppLocalizations.of(context);

  // Seçim, kilitli (değişmeyen) oturumdan yeniden hesaplanır.
  final allPages = settings.allPages && session.pageCount > 1;
  final index = (currentPage - 1).clamp(0, session.pageCount - 1);
  final pageIds = allPages ? null : {session.pages[index].id};
  final total = allPages ? session.pageCount : 1;
  final base = exportBaseName(session.primary.fileName);
  final format = settings.format;
  final padTo = pageNumberWidth(total);
  String nameFor(int i) =>
      allPages ? pageImageFileName(base, i + 1, format, padTo: padTo) : pageImageFileName(base, index + 1, format);
  final zipped = allPages && folder == null;

  final message = ValueNotifier<String>(l10n.exportProgress(1, total));
  final progress = ValueNotifier<double?>(null);
  final cancelled = ValueNotifier<bool>(false);
  // Kullanıcının klasöründe BU işlemde oluşturulan dosyalar (başarısızlıkta silinir).
  final created = <String>[];
  var delivered = false;
  Directory? staging;
  try {
    // Ara dosyalar yalnızca bu kullanıcıya açık özel bir klasörde (şifresiz içerik).
    final work = staging = await Directory.systemTemp.createTemp('pdfree-');
    final out = await Directory(p.join(work.path, 'out')).create();
    if (!context.mounted) return;

    final result = await _runWithPageProgress<String?>(
      context,
      message: message,
      progress: progress,
      cancelled: total > 1 ? cancelled : null,
      task: () async {
        final pdf = await controller.exportToTemp(
          nearPath: p.join(work.path, 'sayfalar.pdf'),
          pageIds: pageIds,
          keepPassword: false, // yalnızca çizmek için; diske kalıcı yazılmaz
        );
        final List<String> files;
        try {
          files = await renderPdfPagesToImages(
            pdfPath: pdf,
            format: format,
            dpi: settings.dpi,
            parallelism: _parallelism,
            shouldStop: () => cancelled.value,
            targetPath: (i, _) async {
              if (folder == null) return p.join(out.path, nameFor(i));
              // Var olan dosyaların üzerine asla yazılmaz: "ad (2).png" …
              final file = await createUniqueFile(folder, nameFor(i));
              created.add(file.path);
              return file.path;
            },
            onPageDone: (done, n) {
              progress.value = done / n;
              message.value = l10n.exportProgress(math.min(done + 1, n), n);
            },
          );
        } finally {
          await SafeFileWriter.discard(pdf);
        }
        if (folder != null) return null; // klasöre yazıldı; teslim edilecek dosya yok
        if (!zipped) return files.single;
        final zip = p.join(work.path, '$base-sayfalar.zip');
        await zipFiles(files, zip);
        if (cancelled.value) throw const PageImageExportCancelled();
        return zip;
      },
    );

    if (result == null) {
      delivered = true;
    } else {
      // Tek resim ya da ZIP: sistem kaydetme penceresi (iptal edilirse sessizce biter).
      final uri = await saveFileWithPicker(
        path: result,
        fileName: p.basename(result),
        mimeType: zipped ? 'application/zip' : format.mimeType,
      );
      if (uri == null) return;
      delivered = true;
    }
    if (context.mounted) showMessage(context, l10n.exportImagesDone(total));
  } on FileTooLargeToSaveException catch (error) {
    if (context.mounted) showMessage(context, l10n.fileTooLargeToSave(formatBytes(error.size)));
  } on PageImageExportCancelled {
    // Kullanıcı vazgeçti: yazılanlar aşağıda silinir.
  } catch (error) {
    debugPrint('Sayfalar resme çevrilemedi: $error');
    if (context.mounted) showMessage(context, l10n.exportImagesFailed);
  } finally {
    if (!delivered) await _deleteFilesQuietly(created);
    if (staging != null) await _deleteQuietly(staging);
    message.dispose();
    progress.dispose();
    cancelled.dispose();
  }
}

Future<void> _deleteFilesQuietly(List<String> paths) async {
  for (final path in paths) {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Silinemezse bırak; kullanıcının klasöründe yarım bir resim kalır.
    }
  }
}

Future<void> _deleteQuietly(Directory dir) async {
  try {
    if (await dir.exists()) await dir.delete(recursive: true);
  } on FileSystemException {
    // Silinemezse sorun değil; klasör yalnızca bu kullanıcıya açıktır.
  }
}

/// Sayfa sayaçlı engelleyici ilerleme penceresi: [runWithProgress] gibi (250 ms sonra
/// açılır) ama metni canlı güncellenir; [cancelled] verilirse "İptal" düğmesi de olur.
Future<T> _runWithPageProgress<T>(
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

/// Seçenekler: sayfalar (tümü / geçerli), biçim (PNG / JPEG), çözünürlük (72 / 150 / 300 dpi).
class _ExportOptionsPanel extends StatefulWidget {
  const _ExportOptionsPanel({
    required this.asSheet,
    required this.initial,
    required this.pageCount,
    required this.currentPage,
  });

  final bool asSheet;
  final ExportImagesSettings initial;
  final int pageCount;
  final int currentPage;

  @override
  State<_ExportOptionsPanel> createState() => _ExportOptionsPanelState();
}

class _ExportOptionsPanelState extends State<_ExportOptionsPanel> {
  late ExportImagesSettings _settings = widget.initial;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final dpiNames = {72: l10n.exportDpiScreen, 150: l10n.exportDpiStandard, 300: l10n.exportDpiHigh};
    final small = Theme.of(context).textTheme.labelSmall;
    return AdaptivePanel(
      asSheet: widget.asSheet,
      title: l10n.exportImagesTitle,
      icon: Icons.image_outlined,
      actionLabel: l10n.actionSave,
      onAction: () => Navigator.pop(context, _settings),
      children: [
        // Tek sayfalık belgede "tümü" ile "geçerli" aynıdır; seçim gösterilmez.
        if (widget.pageCount > 1) ...[
          PanelSectionLabel(l10n.exportPages),
          RadioGroup<bool>(
            groupValue: _settings.allPages,
            onChanged: (value) => setState(() => _settings = _settings.copyWith(allPages: value)),
            child: Column(
              children: [
                RadioListTile<bool>(
                  value: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  title: Text(l10n.exportAllPages(widget.pageCount)),
                ),
                RadioListTile<bool>(
                  value: false,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  title: Text(l10n.exportCurrentPage(widget.currentPage)),
                ),
              ],
            ),
          ),
        ],
        PanelSectionLabel(l10n.exportFormat),
        Padding(
          padding: AdaptivePanel.sectionPadding,
          child: SegmentedButton<PageImageFormat>(
            showSelectedIcon: false,
            segments: [
              for (final format in PageImageFormat.values) ButtonSegment(value: format, label: Text(format.label)),
            ],
            selected: {_settings.format},
            onSelectionChanged: (value) => setState(() => _settings = _settings.copyWith(format: value.single)),
          ),
        ),
        PanelSectionLabel(l10n.exportResolution),
        Padding(
          padding: AdaptivePanel.sectionPadding,
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              for (final dpi in kPageImageDpis)
                ButtonSegment(
                  value: dpi,
                  label: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(dpiNames[dpi] ?? '$dpi', maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text('$dpi dpi', style: small, maxLines: 1),
                      ],
                    ),
                  ),
                ),
            ],
            selected: {_settings.dpi},
            onSelectionChanged: (value) => setState(() => _settings = _settings.copyWith(dpi: value.single)),
          ),
        ),
      ],
    );
  }
}
