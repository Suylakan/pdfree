import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../app/router.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/files/file_picker_service.dart';
import '../../../core/layout/breakpoints.dart';
import '../../../core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import '../../../l10n/app_localizations.dart';
import '../../annotate/application/editor_tools.dart';
import '../../annotate/presentation/tool_widgets.dart';
import '../../insert/presentation/insert_flow.dart';
import '../../pages/presentation/page_organizer.dart';
import '../application/document_controller.dart';
import '../domain/edit_session.dart';
import 'inline_edits.dart';
import 'save_flow.dart';
import 'viewer/pdf_canvas.dart';
import 'viewer/viewer_state.dart';
import 'widgets/document_info_panel.dart';
import '../../ocr/application/document_ocr.dart';
import '../../ocr/presentation/ocr_flow.dart';
import 'tool_actions.dart';
import 'widgets/more_actions_menu.dart';
import 'widgets/page_indicator.dart';
import 'widgets/password_dialog.dart';
import 'widgets/pdf_drop_target.dart';
import 'widgets/thumbnail_grid_sheet.dart';
import 'widgets/thumbnail_sidebar.dart';

// ------------------------------------------------------------------ Kısayol niyetleri
class _ZoomInIntent extends Intent {
  const _ZoomInIntent();
}

class _ZoomOutIntent extends Intent {
  const _ZoomOutIntent();
}

class _FitPageIntent extends Intent {
  const _FitPageIntent();
}

class _CloseDocumentIntent extends Intent {
  const _CloseDocumentIntent();
}

class _UndoIntent extends Intent {
  const _UndoIntent();
}

class _RedoIntent extends Intent {
  const _RedoIntent();
}

class _SaveIntent extends Intent {
  const _SaveIntent();
}

class _SaveAsIntent extends Intent {
  const _SaveAsIntent();
}

class _DeleteSelectionIntent extends Intent {
  const _DeleteSelectionIntent();
}

class _EscapeIntent extends Intent {
  const _EscapeIntent();
}

class _ToolIntent extends Intent {
  const _ToolIntent(this.tool);
  final EditorTool tool;
}

enum _Mode { view, organize }

/// Bir metin alanı odaktayken devre dışı kalan kısayol eylemi: tuş (harf, geri al,
/// sil, Esc) işlenmeden metin alanına bırakılır.
class _UnlessTyping<T extends Intent> extends Action<T> {
  _UnlessTyping(this.onInvoke);

  final void Function(T intent) onInvoke;

  @override
  bool isEnabled(T intent) => !isTypingInTextField();

  @override
  Object? invoke(T intent) {
    onInvoke(intent);
    return null;
  }
}

/// Klavye odağı bir metin düzenleme alanında mı?
bool isTypingInTextField() {
  final context = FocusManager.instance.primaryFocus?.context;
  return context != null && context.findAncestorStateOfType<EditableTextState>() != null;
}

/// Belge görüntüleme / düzenleme ekranı.
///
/// Yerleşim genişliğe göre seçilir:
/// - geniş (masaüstü): üstte araç çubuğu, solda küçük resimler, ortada belge, sağda özellik paneli
/// - dar (telefon): üstte ince başlık, ortada belge, altta tek elle kullanılan araç çubuğu
class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({super.key});

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  final _viewer = ViewerState();
  bool? _showThumbnails; // null = ekran boyutuna göre varsayılan
  bool _showPanel = false;
  bool _showToolStrip = false; // mobil araç şeridi
  _Mode _mode = _Mode.view;
  late final AppLifecycleListener _lifecycle;
  Future<void> _mergeQueue = Future.value();

  static final Map<ShortcutActivator, Intent> _shortcuts = {
    for (final meta in [false, true]) ...{
      SingleActivator(LogicalKeyboardKey.equal, control: !meta, meta: meta): const _ZoomInIntent(),
      SingleActivator(LogicalKeyboardKey.add, control: !meta, meta: meta): const _ZoomInIntent(),
      SingleActivator(LogicalKeyboardKey.numpadAdd, control: !meta, meta: meta): const _ZoomInIntent(),
      SingleActivator(LogicalKeyboardKey.minus, control: !meta, meta: meta): const _ZoomOutIntent(),
      SingleActivator(LogicalKeyboardKey.numpadSubtract, control: !meta, meta: meta): const _ZoomOutIntent(),
      SingleActivator(LogicalKeyboardKey.digit0, control: !meta, meta: meta): const _FitPageIntent(),
      SingleActivator(LogicalKeyboardKey.keyW, control: !meta, meta: meta): const _CloseDocumentIntent(),
      SingleActivator(LogicalKeyboardKey.keyZ, control: !meta, meta: meta): const _UndoIntent(),
      SingleActivator(LogicalKeyboardKey.keyY, control: !meta, meta: meta): const _RedoIntent(),
      SingleActivator(LogicalKeyboardKey.keyZ, control: !meta, meta: meta, shift: true): const _RedoIntent(),
      SingleActivator(LogicalKeyboardKey.keyS, control: !meta, meta: meta): const _SaveIntent(),
      SingleActivator(LogicalKeyboardKey.keyS, control: !meta, meta: meta, shift: true): const _SaveAsIntent(),
    },
    const SingleActivator(LogicalKeyboardKey.delete): const _DeleteSelectionIntent(),
    const SingleActivator(LogicalKeyboardKey.backspace): const _DeleteSelectionIntent(),
    const SingleActivator(LogicalKeyboardKey.escape): const _EscapeIntent(),
    // Tek tuşla araç seçimi
    const SingleActivator(LogicalKeyboardKey.keyV): const _ToolIntent(EditorTool.select),
    const SingleActivator(LogicalKeyboardKey.keyH): const _ToolIntent(EditorTool.highlight),
    const SingleActivator(LogicalKeyboardKey.keyU): const _ToolIntent(EditorTool.underline),
    const SingleActivator(LogicalKeyboardKey.keyK): const _ToolIntent(EditorTool.strikeout),
    const SingleActivator(LogicalKeyboardKey.keyP): const _ToolIntent(EditorTool.ink),
    const SingleActivator(LogicalKeyboardKey.keyN): const _ToolIntent(EditorTool.note),
    const SingleActivator(LogicalKeyboardKey.keyT): const _ToolIntent(EditorTool.text),
    const SingleActivator(LogicalKeyboardKey.keyE): const _ToolIntent(EditorTool.editText),
  };

  DocumentController get _controller => ref.read(documentControllerProvider.notifier);

  /// Geri al / yinele: önce yerinde düzenleme (form alanı, satır) kapanır (yazılan metin tek adım olur
  /// ve geri alınır); yoksa açık metin alanı oturumda artık olmayan metni gösterirdi.
  void _undo() {
    finishInlineEdits(ref);
    _controller.undo();
  }

  void _redo() {
    finishInlineEdits(ref);
    _controller.redo();
  }

  @override
  void initState() {
    super.initState();
    // Masaüstünde pencere kapatılırken kaydedilmemiş değişiklik uyarısı.
    _lifecycle = AppLifecycleListener(onExitRequested: _onExitRequested);
    FocusManager.instance.addListener(_keepKeyboardFocus);
    // Resimlerden / taramadan oluşturulan belge: metin hemen tanınır (aranabilir PDF).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(ocrAfterOpenProvider.notifier).take()) _recognize(scope: OcrScope.withoutText);
    });
  }

  /// Klavye kısayollarının bağlı olduğu düğüm.
  final _editorFocus = FocusNode(debugLabel: 'editor');

  /// Yerinde bir metin alanı / menü kapanınca odak bu ekranın sayfa kapsamına düşerse
  /// (kısayolların ÜSTÜ) düzenleyiciye geri alınır; yoksa Ctrl+Z vb. çalışmaz. Başka bir
  /// sayfa ya da pencere (iletişim kutusu) öndeyse dokunulmaz.
  void _keepKeyboardFocus() {
    final primary = FocusManager.instance.primaryFocus;
    if (!mounted || primary is! FocusScopeNode || _editorFocus.context == null) return;
    if (!identical(primary, _editorFocus.enclosingScope)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(FocusManager.instance.primaryFocus, _editorFocus.enclosingScope)) {
        _editorFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_keepKeyboardFocus);
    _editorFocus.dispose();
    _lifecycle.dispose();
    _viewer.dispose();
    super.dispose();
  }

  Future<AppExitResponse> _onExitRequested() async {
    if (!mounted) return AppExitResponse.exit;
    // Kaydetme sürüyorsa önce bitmesi beklenir; ardından gerekirse sorulur.
    final proceed = await confirmUnsavedChanges(ref, context);
    return proceed ? AppExitResponse.exit : AppExitResponse.cancel;
  }

  /// Kaydetme ya da birleştirme sürüyor mu? (Kaydet / geri al vb. kısayollar bu sırada çalışmaz.)
  bool get _busy => ref.read(documentControllerProvider).busy != null;

  void _save() {
    if (!_busy) saveDocument(ref, context);
  }

  void _saveAs() {
    if (!_busy) saveDocumentAs(ref, context);
  }

  void _compress() {
    if (_busy) return;
    finishInlineEdits(ref);
    compressDocumentAction(ref, context);
  }

  void _recognize({OcrScope? scope}) {
    if (!_busy) recognizeDocumentText(ref, context, currentPage: _viewer.currentPage.value ?? 1, scope: scope);
  }

  void _exportImages() {
    if (_busy) return;
    finishInlineEdits(ref);
    exportImagesAction(ref, context, currentPage: _viewer.currentPage.value ?? 1);
  }

  /// Kaydetme belgeyi kaybettiyse (ör. kaydedildi ama yeniden açılamadı) ana ekrana dön.
  void _leaveIfDocumentLost() {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final docState = ref.read(documentControllerProvider);
    if (docState.session != null || docState.busy != null) return;
    _resetTools();
    final router = GoRouter.of(context);
    router.canPop() ? router.pop() : router.go(AppRoutes.home);
  }

  /// Seçili içerik artık yoksa (geri al, başka belge, kaydedip yeniden açma) seçimi kaldır;
  /// yoksa görüntüleyici kaydırması kapalı kalır ve Sil boş bir geçmiş adımı ekler.
  void _dropStaleSelection() {
    if (!mounted) return;
    final selection = ref.read(overlaySelectionProvider);
    if (selection == null) return;
    final session = ref.read(editSessionProvider);
    final exists = session?.pageById(selection.pageId)?.overlays.any((o) => o.id == selection.overlayId) ?? false;
    if (!exists) ref.read(overlaySelectionProvider.notifier).clear();
  }

  /// Belgeyi kapatıp ana ekrana döner (kaydedilmemiş değişiklik varsa sorar).
  Future<void> _closeDocument() async {
    if (!await confirmUnsavedChanges(ref, context) || !mounted) return;
    _resetTools();
    _controller.close();
    final router = GoRouter.of(context);
    router.canPop() ? router.pop() : router.go(AppRoutes.home);
  }

  void _resetTools() {
    ref.read(editorToolProvider.notifier).select(EditorTool.select);
    ref.read(overlaySelectionProvider.notifier).clear();
  }

  void _deleteSelection() {
    final selection = ref.read(overlaySelectionProvider);
    if (selection == null || _controller.isSaving) return;
    ref.read(overlaySelectionProvider.notifier).clear();
    _controller.removeOverlay(selection.pageId, selection.overlayId);
  }

  void _escape() {
    if (ref.read(overlaySelectionProvider) != null) {
      ref.read(overlaySelectionProvider.notifier).clear();
    } else if (ref.read(editorToolProvider) != EditorTool.select) {
      ref.read(editorToolProvider.notifier).select(EditorTool.select);
    } else if (_mode == _Mode.organize) {
      setState(() => _mode = _Mode.view);
    }
  }

  void _setMode(_Mode mode) {
    finishInlineEdits(ref);
    _resetTools();
    setState(() => _mode = mode);
  }

  /// Geçerli (görünen) sayfa: görünüm belgesindeki sayfa + oturumdaki referans.
  (PdfPage, int)? _currentPage(EditSession session, PdfDocument viewDoc) {
    final index = ((_viewer.currentPage.value ?? 1) - 1).clamp(0, session.pageCount - 1);
    if (index >= viewDoc.pages.length) return null;
    return (viewDoc.pages[index], index);
  }

  Future<void> _insertImage(EditSession session, PdfDocument viewDoc) async {
    final current = _currentPage(session, viewDoc);
    if (current == null) return;
    await insertImage(ref, context, page: current.$1, pageRef: session.pages[current.$2]);
  }

  Future<void> _insertSignature(EditSession session, PdfDocument viewDoc) async {
    final current = _currentPage(session, viewDoc);
    if (current == null) return;
    await insertSignature(ref, context, page: current.$1, pageRef: session.pages[current.$2]);
  }

  /// Başka bir PDF'i belgeye ekler (birleştirme). Sırayla çalışır.
  void _queueInsertPdf(String? path, {int? index}) {
    // Hata olsa bile kuyruk hep NORMAL tamamlanır; yoksa sonraki eklemeler hiç çalışmaz.
    _mergeQueue = _mergeQueue.then((_) async {
      try {
        await _insertPdf(path, index: index);
      } catch (_) {
        if (mounted) _showMergeError(const OpenFailedFailure('merge'));
      }
    });
  }

  Future<void> _insertPdf(String? path, {int? index}) async {
    if (!mounted) return;
    final picked = path ?? await ref.read(filePickerServiceProvider).pickPdf();
    if (picked == null || !mounted) return;
    final failure = await _controller.insertDocument(
      picked,
      index: index,
      promptPassword: (request) => showPasswordDialog(context, request),
    );
    if (!mounted || failure == null || failure is PasswordCancelledFailure) return;
    _showMergeError(failure);
  }

  void _showMergeError(AppFailure failure) {
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(failure is NotAPdfFailure ? l10n.errorNotPdf : l10n.errorOpenFailed),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Başka bir belgeye geçilince görünüm durumunu sıfırla.
    ref.listen<EditSession?>(editSessionProvider, (previous, next) {
      if (previous?.viewId != next?.viewId && previous?.primary.path != next?.primary.path) {
        _viewer.currentPage.value = null;
      }
      // Seçim kontrolü derleme sırasına denk gelmesin diye hemen ardından yapılır.
      scheduleMicrotask(_dropStaleSelection);
    });
    // Kaydetme belgesiz bittiyse (yeniden açılamadı) boş ekranda kalma.
    ref.listen<DocumentState>(documentControllerProvider, (previous, next) {
      if (previous?.busy == DocumentBusy.saving && next.busy == null && next.session == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _leaveIfDocumentLost());
      }
    });

    final docState = ref.watch(documentControllerProvider);
    final saving = docState.busy == DocumentBusy.saving;
    final session = docState.session;
    final viewDoc = session == null ? null : ref.watch(pdfrxEngineProvider).viewDocument(session.viewId);
    final l10n = AppLocalizations.of(context);

    if (session == null || viewDoc == null) {
      // Kaydetme sırasında belge kısa süreliğine yeniden yüklenir.
      return Scaffold(
        body: Center(
          child: docState.busy == null
              ? const SizedBox.shrink()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    Text(l10n.savingDocument),
                  ],
                ),
        ),
      );
    }

    final actions = <Type, Action<Intent>>{
      _ZoomInIntent: CallbackAction<_ZoomInIntent>(onInvoke: (_) => _viewer.zoomIn()),
      _ZoomOutIntent: CallbackAction<_ZoomOutIntent>(onInvoke: (_) => _viewer.zoomOut()),
      _FitPageIntent: CallbackAction<_FitPageIntent>(onInvoke: (_) => _viewer.fitPage()),
      _CloseDocumentIntent: CallbackAction<_CloseDocumentIntent>(onInvoke: (_) => _closeDocument()),
      // Kaydetme sürerken bunlar denetleyicide de engellenir; burada ayrıca hiç başlatılmaz.
      // Bir metin alanına yazılırken (ör. form alanı) bu tuşlar alana bırakılır.
      _UndoIntent: _UnlessTyping<_UndoIntent>((_) => _undo()),
      _RedoIntent: _UnlessTyping<_RedoIntent>((_) => _redo()),
      _SaveIntent: CallbackAction<_SaveIntent>(onInvoke: (_) => _save()),
      _SaveAsIntent: CallbackAction<_SaveAsIntent>(onInvoke: (_) => _saveAs()),
      _DeleteSelectionIntent: _UnlessTyping<_DeleteSelectionIntent>((_) => _deleteSelection()),
      _EscapeIntent: _UnlessTyping<_EscapeIntent>((_) => _escape()),
      _ToolIntent: _UnlessTyping<_ToolIntent>((intent) {
        if (_mode == _Mode.view) ref.read(editorToolProvider.notifier).select(intent.tool);
      }),
    };

    return PopScope(
      // Kaydetme / birleştirme sürerken geri tuşu önce onun bitmesini bekler.
      canPop: !docState.isDirty && docState.busy == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _resetTools();
          _controller.close();
        } else {
          _closeDocument();
        }
      },
      child: Shortcuts(
        shortcuts: _shortcuts,
        child: Actions(
          actions: actions,
          child: Focus(
            focusNode: _editorFocus,
            autofocus: true,
            child: PdfDropTarget(
              onPdfDropped: _mode == _Mode.organize ? (path) => _queueInsertPdf(path) : null,
              // Kaydetme sürerken belgeye dokunulamaz (kaydedilen sürüm sabit kalmalı).
              child: AbsorbPointer(
                absorbing: saving,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final sizeClass = WindowSizeClass.fromWidth(constraints.maxWidth);
                    return sizeClass.isCompact
                        ? _buildCompact(context, docState, session, viewDoc)
                        : _buildWide(context, docState, session, viewDoc, sizeClass);
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _center(EditSession session, PdfDocument viewDoc, {required bool wide}) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: _mode == _Mode.organize
          ? PageOrganizer(
              key: const ValueKey('organize'),
              document: viewDoc,
              onInsertPdf: (index) => _queueInsertPdf(null, index: index),
              onExtract: (ids) => extractPages(ref, context, ids),
              onDone: () => _setMode(_Mode.view),
            )
          : Column(
              key: const ValueKey('view'),
              children: [
                FormFieldsBanner(sourceId: session.primarySourceId),
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(child: PdfCanvas(document: viewDoc, viewId: session.viewId, viewer: _viewer)),
                      if (wide)
                        Positioned(
                          right: 16,
                          bottom: 16,
                          child: _ZoomPill(viewer: _viewer, pageCount: session.pageCount),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  // ---------------------------------------------------------------- Masaüstü / tablet

  Widget _buildWide(
    BuildContext context,
    DocumentState docState,
    EditSession session,
    PdfDocument viewDoc,
    WindowSizeClass sizeClass,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final showThumbnails = _mode == _Mode.view && (_showThumbnails ?? sizeClass.isExpanded);
    final tool = ref.watch(editorToolProvider);
    final hasSelection = ref.watch(overlaySelectionProvider) != null;
    // Sağ panel: bir araç ya da seçim varsa otomatik açılır.
    final showPanel = _mode == _Mode.view && (_showPanel || tool != EditorTool.select || hasSelection);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _DesktopToolbar(
              session: session,
              docState: docState,
              mode: _mode,
              thumbnailsVisible: showThumbnails,
              panelVisible: showPanel,
              onClose: _closeDocument,
              onToggleThumbnails: () => setState(() => _showThumbnails = !showThumbnails),
              onTogglePanel: () => setState(() => _showPanel = !_showPanel),
              onToggleOrganize: () => _setMode(_mode == _Mode.view ? _Mode.organize : _Mode.view),
              onUndo: _undo,
              onRedo: _redo,
              onSave: docState.busy == null ? _save : null,
              onSaveAs: docState.busy == null ? _saveAs : null,
              tools: AnnotationToolButtons(
                onInsertImage: () => _insertImage(session, viewDoc),
                onInsertSignature: () => _insertSignature(session, viewDoc),
              ),
              moreActions: MoreActionsMenu(onCompress: _compress, onExportImages: _exportImages, onRecognize: _recognize),
            ),
            if (docState.busy != null) const LinearProgressIndicator(minHeight: 2) else const Divider(height: 1),
            Expanded(
              child: Row(
                children: [
                  _SidePanel(
                    visible: showThumbnails,
                    alignment: Alignment.centerLeft,
                    width: ThumbnailSidebar.width,
                    color: scheme.surfaceContainerLow,
                    child: ThumbnailSidebar(document: viewDoc, pageCount: session.pageCount, viewer: _viewer),
                  ),
                  Expanded(child: _center(session, viewDoc, wide: true)),
                  _SidePanel(
                    visible: showPanel,
                    alignment: Alignment.centerRight,
                    width: 288,
                    color: scheme.surfaceContainerLow,
                    child: tool != EditorTool.select || hasSelection
                        ? const ToolOptionsPanel()
                        : DocumentInfoPanel(source: session.primary, pageCount: session.pageCount),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- Telefon

  Widget _buildCompact(BuildContext context, DocumentState docState, EditSession session, PdfDocument viewDoc) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(tooltip: l10n.viewerCloseDocument, icon: const Icon(Icons.arrow_back), onPressed: _closeDocument),
        title: _Title(session: session, dirty: docState.isDirty),
        titleTextStyle: Theme.of(context).textTheme.titleMedium,
        actions: [
          IconButton(
            tooltip: l10n.actionUndo,
            icon: const Icon(Icons.undo),
            onPressed: docState.canUndo ? _undo : null,
          ),
          IconButton(
            tooltip: l10n.actionRedo,
            icon: const Icon(Icons.redo),
            onPressed: docState.canRedo ? _redo : null,
          ),
          IconButton(
            tooltip: l10n.actionSave,
            icon: const Icon(Icons.save_outlined),
            onPressed: docState.busy == null ? _save : null,
          ),
          MoreActionsMenu(
            onCompress: _compress,
            onExportImages: _exportImages,
            onRecognize: _recognize,
            onShowInfo: () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              useSafeArea: true,
              builder: (_) => DocumentInfoPanel(source: session.primary, pageCount: session.pageCount),
            ),
          ),
        ],
        bottom: docState.busy != null
            ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
            : null,
      ),
      body: _center(session, viewDoc, wide: false),
      bottomNavigationBar: _mode == _Mode.organize
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Araç şeridi: ihtiyaç olunca açılır
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: _showToolStrip
                      ? Material(
                          color: scheme.surfaceContainer,
                          child: SafeArea(
                            top: false,
                            bottom: false,
                            child: Row(
                              children: [
                                Expanded(
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    child: AnnotationToolButtons(
                                      onInsertImage: () => _insertImage(session, viewDoc),
                                      onInsertSignature: () => _insertSignature(session, viewDoc),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: l10n.toolOptions,
                                  icon: const Icon(Icons.tune),
                                  onPressed: () => showModalBottomSheet<void>(
                                    context: context,
                                    showDragHandle: true,
                                    useSafeArea: true,
                                    builder: (_) => const ToolOptionsPanel(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                ),
                BottomAppBar(
                  height: 64,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: l10n.viewerPages,
                        icon: const Icon(Icons.grid_view_rounded),
                        onPressed: () => showThumbnailGridSheet(
                          context,
                          document: viewDoc,
                          pageCount: session.pageCount,
                          viewer: _viewer,
                        ),
                      ),
                      IconButton(
                        tooltip: l10n.pagesOrganize,
                        icon: const Icon(Icons.auto_awesome_motion_outlined),
                        onPressed: () => _setMode(_Mode.organize),
                      ),
                      IconButton(
                        tooltip: l10n.toolAnnotate,
                        isSelected: _showToolStrip,
                        icon: const Icon(Icons.edit_outlined),
                        selectedIcon: const Icon(Icons.edit),
                        onPressed: () {
                          if (_showToolStrip) _resetTools();
                          setState(() => _showToolStrip = !_showToolStrip);
                        },
                      ),
                      const Spacer(),
                      PageIndicator(viewer: _viewer, pageCount: session.pageCount),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

/// Başlık + kaydedilmemiş değişiklik noktası.
class _Title extends StatelessWidget {
  const _Title({required this.session, required this.dirty});

  final EditSession session;
  final bool dirty;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (session.isProtected) ...[
          Tooltip(
            message: AppLocalizations.of(context).securityProtectedBadge,
            child: Icon(Icons.lock, size: 16, color: scheme.primary),
          ),
          const SizedBox(width: 6),
        ],
        Flexible(child: Text(session.primary.fileName, overflow: TextOverflow.ellipsis)),
        if (dirty) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: AppLocalizations.of(context).unsavedMark,
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
            ),
          ),
        ],
      ],
    );
  }
}

/// Açılıp kapanırken yumuşakça kayan yan panel.
class _SidePanel extends StatelessWidget {
  const _SidePanel({
    required this.visible,
    required this.alignment,
    required this.width,
    required this.color,
    required this.child,
  });

  final bool visible;
  final Alignment alignment;
  final double width;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final divider = const VerticalDivider(width: 1);
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: alignment,
      child: visible
          ? Row(
              children: [
                if (alignment == Alignment.centerRight) divider,
                SizedBox(width: width, child: ColoredBox(color: color, child: child)),
                if (alignment == Alignment.centerLeft) divider,
              ],
            )
          : const SizedBox(height: double.infinity),
    );
  }
}

/// Masaüstü: belgenin sağ altında yüzen yakınlaştırma kontrolü.
class _ZoomPill extends StatelessWidget {
  const _ZoomPill({required this.viewer, required this.pageCount});

  final ViewerState viewer;
  final int pageCount;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Card(
      elevation: 3,
      shape: const StadiumBorder(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(tooltip: '${l10n.viewerZoomOut} (Ctrl −)', icon: const Icon(Icons.remove), onPressed: viewer.zoomOut),
            PageIndicator(viewer: viewer, pageCount: pageCount),
            IconButton(tooltip: '${l10n.viewerZoomIn} (Ctrl +)', icon: const Icon(Icons.add), onPressed: viewer.zoomIn),
            IconButton(
              tooltip: '${l10n.viewerFitPage} (Ctrl+0)',
              icon: const Icon(Icons.fit_screen_outlined),
              onPressed: viewer.fitPage,
            ),
          ],
        ),
      ),
    );
  }
}

/// Masaüstü üst araç çubuğu.
class _DesktopToolbar extends StatelessWidget {
  const _DesktopToolbar({
    required this.session,
    required this.docState,
    required this.mode,
    required this.thumbnailsVisible,
    required this.panelVisible,
    required this.onClose,
    required this.onToggleThumbnails,
    required this.onTogglePanel,
    required this.onToggleOrganize,
    required this.onUndo,
    required this.onRedo,
    required this.onSave,
    required this.onSaveAs,
    required this.tools,
    required this.moreActions,
  });

  final EditSession session;
  final DocumentState docState;
  final _Mode mode;
  final bool thumbnailsVisible;
  final bool panelVisible;
  final VoidCallback onClose;
  final VoidCallback onToggleThumbnails;
  final VoidCallback onTogglePanel;
  final VoidCallback onToggleOrganize;
  final VoidCallback onUndo;
  final VoidCallback onRedo;

  /// `null` = kaydetme / birleştirme sürüyor (düğmeler pasif).
  final VoidCallback? onSave;
  final VoidCallback? onSaveAs;
  final Widget tools;
  final Widget moreActions;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final organizing = mode == _Mode.organize;
    return Material(
      color: theme.colorScheme.surface,
      child: SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              IconButton(tooltip: '${l10n.viewerCloseDocument} (Ctrl+W)', icon: const Icon(Icons.arrow_back), onPressed: onClose),
              IconButton(
                tooltip: thumbnailsVisible ? l10n.viewerHideThumbnails : l10n.viewerShowThumbnails,
                isSelected: thumbnailsVisible,
                icon: const Icon(Icons.view_sidebar_outlined),
                selectedIcon: const Icon(Icons.view_sidebar),
                onPressed: organizing ? null : onToggleThumbnails,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: DefaultTextStyle.merge(
                  style: theme.textTheme.titleMedium,
                  child: _Title(session: session, dirty: docState.isDirty),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: '${l10n.actionUndo} (Ctrl+Z)',
                icon: const Icon(Icons.undo),
                onPressed: docState.canUndo ? onUndo : null,
              ),
              IconButton(
                tooltip: '${l10n.actionRedo} (Ctrl+Y)',
                icon: const Icon(Icons.redo),
                onPressed: docState.canRedo ? onRedo : null,
              ),
              const SizedBox(height: 24, child: VerticalDivider(width: 16)),
              // Araçlar dar pencerede yatay kaydırılır
              Flexible(
                flex: 3,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 150),
                  opacity: organizing ? 0.35 : 1,
                  child: IgnorePointer(
                    ignoring: organizing,
                    child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: tools),
                  ),
                ),
              ),
              const SizedBox(height: 24, child: VerticalDivider(width: 16)),
              IconButton(
                tooltip: l10n.pagesOrganize,
                isSelected: organizing,
                icon: const Icon(Icons.auto_awesome_motion_outlined),
                selectedIcon: const Icon(Icons.auto_awesome_motion),
                onPressed: onToggleOrganize,
              ),
              const SizedBox(width: 4),
              // Kaydet + açılır menüde "Farklı kaydet"
              MenuAnchor(
                menuChildren: [
                  MenuItemButton(
                    leadingIcon: const Icon(Icons.save_as_outlined),
                    shortcut: const SingleActivator(LogicalKeyboardKey.keyS, control: true, shift: true),
                    onPressed: onSaveAs,
                    child: Text(l10n.actionSaveAs),
                  ),
                ],
                builder: (context, controller, _) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Tooltip(
                      message: '${l10n.actionSave} (Ctrl+S)',
                      child: FilledButton.icon(
                        onPressed: onSave,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(l10n.actionSave),
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.actionSaveAs,
                      icon: const Icon(Icons.arrow_drop_down),
                      onPressed: () => controller.isOpen ? controller.close() : controller.open(),
                    ),
                  ],
                ),
              ),
              moreActions,
              IconButton(
                tooltip: l10n.viewerDocumentInfo,
                isSelected: panelVisible,
                icon: const Icon(Icons.info_outline),
                selectedIcon: const Icon(Icons.info),
                onPressed: organizing ? null : onTogglePanel,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
