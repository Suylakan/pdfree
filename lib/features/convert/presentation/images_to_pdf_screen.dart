import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/router.dart';
import '../../../core/layout/breakpoints.dart';
import '../../../core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import '../../../l10n/app_localizations.dart';
import '../../document/application/document_controller.dart';
import '../../document/presentation/save_flow.dart';
import '../../ocr/application/document_ocr.dart';
import '../../scan/presentation/scan_editor_screen.dart';
import '../application/convert_controller.dart';
import '../application/convert_pdf_builder.dart';
import '../domain/convert_item.dart';
import 'widgets/convert_options_panel.dart';

/// Kamerayla tarama yalnızca telefon / tablette (sistem kamera uygulaması).
bool get isCameraScanSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// Sürükle-bırak yalnızca masaüstünde (testte kapalı).
bool get _dropSupported =>
    !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST') && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

const _imageExtensions = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.heic', '.heif'};

/// "Resimlerden PDF" / "Belge tara" ekranı.
///
/// Kullanıcı resim ekler ya da kamerayla sayfa tarar, sıralar, kırpar / düzeltir ve
/// "PDF oluştur" der. Oluşan PDF adsız belge olarak düzenleyicide açılır; kaydedilene
/// kadar yalnızca uygulamanın özel geçici klasöründe durur.
class ImagesToPdfScreen extends ConsumerStatefulWidget {
  const ImagesToPdfScreen({super.key, this.startWithCamera = false});

  /// Ekran açılır açılmaz kamera başlatılsın mı? (Ana ekrandaki "Belge tara")
  final bool startWithCamera;

  @override
  ConsumerState<ImagesToPdfScreen> createState() => _ImagesToPdfScreenState();
}

class _ImagesToPdfScreenState extends ConsumerState<ImagesToPdfScreen> {
  bool _busy = false;
  bool _dragging = false;

  ConvertController get _controller => ref.read(convertControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    if (widget.startWithCamera && isCameraScanSupported) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_scan());
      });
    }
  }

  // ---------------------------------------------------------------- Ekleme

  Future<void> _addImages() async {
    if (_busy) return;
    final files = await FilePicker.pickFiles(
      type: FileType.image,
      windowsOptions: const WindowsOptions(lockParentWindow: true),
      linuxOptions: const LinuxOptions(lockParentWindow: true),
    );
    final paths = [for (final f in files) ?f.path];
    if (paths.isEmpty || !mounted) return;
    await _addPaths(paths);
  }

  Future<void> _addPaths(List<String> paths) async {
    final failed = await _controller.addFiles(paths);
    if (failed > 0 && mounted) showMessage(context, AppLocalizations.of(context).convertImageFailed);
  }

  void _onDrop(DropDoneDetails details) {
    setState(() => _dragging = false);
    final paths = [
      for (final f in details.files)
        if (_imageExtensions.contains(p.extension(f.path).toLowerCase())) f.path,
    ];
    if (paths.isNotEmpty) unawaited(_addPaths(paths));
  }

  /// Kamerayla çek → kenarları bul → düzenle; "sonraki sayfa" denirse tekrar.
  Future<void> _scan() async {
    if (_busy || !isCameraScanSupported) return;
    final l10n = AppLocalizations.of(context);
    while (mounted) {
      final XFile? shot;
      try {
        shot = await ImagePicker().pickImage(source: ImageSource.camera, requestFullMetadata: false);
      } catch (_) {
        if (mounted) showMessage(context, l10n.scanNoCamera);
        return;
      }
      if (shot == null || !mounted) return;
      final path = await _keepPrivately(shot.path);
      if (!mounted) return;
      final result = await showScanEditor(context, source: _controller.sourceFor(path), offerScanNext: true);
      if (!mounted) return;
      if (result == null) {
        // Vazgeçildi: çekilen fotoğraf uygulamanın önbelleğinde kalmasın.
        await _controller.discardFile(path, owned: true);
        return;
      }
      _controller.addScanned(
        path: path,
        source: result.source,
        quad: result.quad,
        filter: result.filter,
        quarterTurns: result.quarterTurns,
        preview: result.preview,
      );
      if (!result.scanNext) return;
    }
  }

  /// Bu ekranın çekimleri için özel klasör (adı "pdfree-" ile başlar: uygulama çökerse
  /// bir sonraki açılışta temizlenir; belge fotoğrafları önbellekte unutulmaz).
  Directory? _scanDir;

  Future<String> _keepPrivately(String path) async {
    try {
      final dir = _scanDir ??= await Directory.systemTemp.createTemp('pdfree-scan-');
      final target = p.join(dir.path, p.basename(path));
      try {
        return (await File(path).rename(target)).path;
      } on FileSystemException {
        final copy = await File(path).copy(target);
        await File(path).delete();
        return copy.path;
      }
    } on FileSystemException {
      return path; // taşınamazsa olduğu yerde kullanılır
    }
  }

  @override
  void dispose() {
    final dir = _scanDir;
    if (dir != null) {
      // Sayfa dosyalarını denetleyici siler; boşalan klasör de kaldırılır (biraz sonra).
      Future<void>.delayed(const Duration(seconds: 2), () async {
        try {
          if (await dir.exists() && await dir.list().isEmpty) await dir.delete();
        } on FileSystemException {
          // Önemli değil: açılışta temizlenir.
        }
      });
    }
    super.dispose();
  }

  // ---------------------------------------------------------------- Sayfa işlemleri

  Future<void> _edit(ConvertItem item) async {
    if (_busy) return;
    final result = await showScanEditor(
      context,
      source: _controller.sourceFor(item.path),
      // Hiç düzenlenmemiş resimde kenarlar otomatik aranır.
      quad: item.isEdited ? item.quad : null,
      filter: item.filter,
      quarterTurns: item.quarterTurns,
    );
    if (result == null || !mounted) return;
    _controller.applyEdit(
      item.id,
      quad: result.quad,
      filter: result.filter,
      quarterTurns: result.quarterTurns,
      preview: result.preview,
      source: result.source,
    );
  }

  Future<void> _showOptions() async {
    final l10n = AppLocalizations.of(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => Consumer(
        builder: (context, ref, _) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.toolOptions, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 16),
              ConvertOptionsPanel(
                options: ref.watch(convertControllerProvider).options,
                onChanged: ref.read(convertControllerProvider.notifier).setOptions,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- PDF oluştur

  Future<void> _create() async {
    final state = ref.read(convertControllerProvider);
    if (_busy || state.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    Directory? dir;
    try {
      // Adsız belge kendi özel klasöründe (yalnızca bu kullanıcıya açık); belge kapanınca silinir.
      dir = await Directory.systemTemp.createTemp('pdfree-new-');
      final title = state.hasCameraPages ? l10n.untitledScan : l10n.untitledImages;
      final stamp = DateFormat('yyyy-MM-dd HH.mm').format(DateTime.now());
      final path = p.join(dir.path, '$title $stamp.pdf');
      if (!mounted) return;
      final engine = ref.read(pdfEngineProvider);
      final loaders = _controller.pageLoaders();
      await runWithProgress<void>(
        context,
        l10n.convertCreating,
        (progress) => createImagesPdf(
          engine: engine,
          pages: loaders,
          options: state.options,
          destination: path,
          onProgress: (v) => progress.value = v,
        ),
      );
      if (!mounted) return;
      final failure = await ref.read(documentControllerProvider.notifier).openUntitled(path);
      if (!mounted) return;
      if (failure != null) {
        showMessage(context, l10n.convertFailed);
        return;
      }
      dir = null; // artık belgenin; kapanınca denetleyici siler
      if (state.options.recognizeText) ref.read(ocrAfterOpenProvider.notifier).request();
      context.pushReplacement(AppRoutes.editor);
    } catch (error) {
      debugPrint('Resimlerden PDF oluşturulamadı: $error');
      if (mounted) showMessage(context, l10n.convertFailed);
    } finally {
      if (dir != null) {
        try {
          await dir.delete(recursive: true);
        } on FileSystemException {
          // Sistem geçici klasörü; silinemezse sorun değil.
        }
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmDiscard() async {
    if (ref.read(convertControllerProvider).isEmpty) return true;
    final l10n = AppLocalizations.of(context);
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.delete_outline),
        title: Text(l10n.convertDiscardTitle),
        content: Text(l10n.convertDiscardMessage),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.actionCancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.convertDiscard)),
        ],
      ),
    );
    return discard ?? false;
  }

  // ---------------------------------------------------------------- Arayüz

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(convertControllerProvider);
    final scheme = Theme.of(context).colorScheme;
    final wideScreen = WindowSizeClass.fromWidth(MediaQuery.sizeOf(context).width).isExpanded;

    Widget body = LayoutBuilder(
      builder: (context, constraints) {
        final wide = WindowSizeClass.fromWidth(constraints.maxWidth).isExpanded;
        final list = state.isEmpty
            ? _EmptyState(onAdd: _addImages, onScan: isCameraScanSupported ? _scan : null)
            : _PageList(
                items: state.items,
                onReorder: _controller.move,
                onEdit: _edit,
                onRotate: (item) => _controller.rotate(item.id),
                onRemove: (item) => _controller.remove(item.id),
              );
        if (!wide) return list;
        // Geniş ekranda seçenekler sağ panelde sürekli görünür.
        return Row(
          children: [
            Expanded(child: list),
            const VerticalDivider(width: 1),
            SizedBox(
              width: 320,
              child: ColoredBox(
                color: scheme.surfaceContainerLow,
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    ConvertOptionsPanel(options: state.options, onChanged: _controller.setOptions),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );

    if (_dropSupported) {
      body = DropTarget(
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        onDragDone: _onDrop,
        child: Stack(
          children: [
            body,
            if (_dragging)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.08),
                      border: Border.all(color: scheme.primary, width: 2),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return PopScope(
      canPop: state.isEmpty && !_busy,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _busy) return;
        if (await _confirmDiscard() && context.mounted) context.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.convertTitle),
          actions: [
            if (!wideScreen) IconButton(tooltip: l10n.toolOptions, icon: const Icon(Icons.tune), onPressed: _showOptions),
          ],
        ),
        body: body,
        bottomNavigationBar: BottomAppBar(
          height: 72,
          child: Row(
            children: [
              IconButton(
                tooltip: l10n.convertAddImages,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                onPressed: _busy ? null : _addImages,
              ),
              if (isCameraScanSupported)
                IconButton(
                  tooltip: l10n.convertAddScan,
                  icon: const Icon(Icons.document_scanner_outlined),
                  onPressed: _busy ? null : _scan,
                ),
              const Spacer(),
              FilledButton.icon(
                onPressed: state.isEmpty || _busy ? null : _create,
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: Text(l10n.convertCreate),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd, this.onScan});

  final VoidCallback onAdd;
  final VoidCallback? onScan;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.collections_outlined, size: 56, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text(
              l10n.convertEmpty,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                if (onScan != null)
                  FilledButton.icon(
                    onPressed: onScan,
                    icon: const Icon(Icons.document_scanner_outlined),
                    label: Text(l10n.convertAddScan),
                  ),
                OutlinedButton.icon(
                  onPressed: onAdd,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(l10n.convertAddImages),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Sürükleyerek sıralanabilen sayfa listesi.
class _PageList extends StatelessWidget {
  const _PageList({
    required this.items,
    required this.onReorder,
    required this.onEdit,
    required this.onRotate,
    required this.onRemove,
  });

  final List<ConvertItem> items;
  final void Function(int from, int to) onReorder;
  final ValueChanged<ConvertItem> onEdit;
  final ValueChanged<ConvertItem> onRotate;
  final ValueChanged<ConvertItem> onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ReorderableListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: items.length,
          // Yeni konum, öğe çıkarıldıktan SONRAKİ listeye göredir.
          onReorderItem: onReorder,
          itemBuilder: (context, index) {
            final item = items[index];
            return Card.outlined(
              key: ValueKey(item.id),
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onEdit(item),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: [
                      SizedBox(width: 88, height: 112, child: _Thumbnail(item: item)),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          '${index + 1}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(tooltip: l10n.convertEdit, icon: const Icon(Icons.crop), onPressed: () => onEdit(item)),
                      IconButton(
                        tooltip: l10n.scanRotate,
                        icon: const Icon(Icons.rotate_right),
                        onPressed: () => onRotate(item),
                      ),
                      IconButton(
                        tooltip: l10n.convertRemove,
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => onRemove(item),
                      ),
                      // Masaüstünde sürükleme tutamacı (telefonda uzun basıp sürükleyin).
                      ReorderableDragStartListener(
                        index: index,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Icon(Icons.drag_indicator),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
          buildDefaultDragHandles: false,
        ),
      ),
    );
  }
}

/// Sayfanın küçük resmi: düzenlenmişse işlenmiş önizleme, değilse dosyanın kendisi
/// (küçültülerek çözülür; EXIF yönü uygulanır). Döndürme anında gösterilir.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.item});

  final ConvertItem item;

  @override
  Widget build(BuildContext context) {
    final preview = item.preview;
    final Widget image = item.isEdited && preview != null
        ? Image.memory(preview.jpegBytes, fit: BoxFit.contain, gaplessPlayback: true)
        : Image.file(
            File(item.path),
            fit: BoxFit.contain,
            cacheWidth: 240,
            gaplessPlayback: true,
            errorBuilder: (context, error, stackTrace) => const Icon(Icons.broken_image_outlined),
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: RotatedBox(quarterTurns: item.quarterTurns, child: image),
      ),
    );
  }
}
