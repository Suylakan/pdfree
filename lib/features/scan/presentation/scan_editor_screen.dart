import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/layout/breakpoints.dart';
import '../../../l10n/app_localizations.dart';
import '../../document/presentation/save_flow.dart' show showMessage;
import '../application/scan_processing.dart';
import 'scan_images.dart';
import 'widgets/quad_editor.dart';

/// Tarama düzenleyicisinin sonucu.
class ScanEditorResult {
  const ScanEditorResult({
    required this.source,
    required this.quad,
    required this.filter,
    required this.quarterTurns,
    this.preview,
    this.scanNext = false,
  });

  /// Çözülmüş kaynak (arka planda tam çözünürlüklü işlem için yeniden kullanılır).
  final ScanSource source;
  final ScanQuad quad;
  final ScanFilter filter;

  /// Saat yönünde çeyrek tur.
  final int quarterTurns;

  /// [quad] + [filter] ile işlenmiş küçük önizleme (DÖNDÜRÜLMEMİŞ). Hazır değilse `null`.
  final ProcessedScan? preview;

  /// Kullanıcı "onayla ve sonraki sayfayı tara" dedi mi?
  final bool scanNext;
}

/// Tarama düzenleyicisini tam ekran açar. Vazgeçilirse `null`.
///
/// [quad] verilmezse belge kenarları otomatik bulunur (bulunamazsa tüm resim + ipucu).
/// [offerScanNext]: "onayla ve sonraki sayfayı tara" düğmesi de gösterilir (kamera akışı).
Future<ScanEditorResult?> showScanEditor(
  BuildContext context, {
  required Future<ScanSource> source,
  ScanQuad? quad,
  ScanFilter filter = ScanFilter.enhanced,
  int quarterTurns = 0,
  bool offerScanNext = false,
}) {
  return Navigator.of(context).push<ScanEditorResult>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => ScanEditorScreen(
        source: source,
        initialQuad: quad,
        initialFilter: filter,
        initialQuarterTurns: quarterTurns,
        offerScanNext: offerScanNext,
      ),
    ),
  );
}

/// Kırp ve düzelt: köşe tutamaçlı dörtgen, filtreler, döndürme ve canlı sonuç önizlemesi.
///
/// Tüm görüntü işleme arka plan isolate'larında yapılır; arayüz takılmaz.
class ScanEditorScreen extends StatefulWidget {
  const ScanEditorScreen({
    required this.source,
    this.initialQuad,
    this.initialFilter = ScanFilter.enhanced,
    this.initialQuarterTurns = 0,
    this.offerScanNext = false,
    super.key,
  });

  final Future<ScanSource> source;
  final ScanQuad? initialQuad;
  final ScanFilter initialFilter;
  final int initialQuarterTurns;
  final bool offerScanNext;

  @override
  State<ScanEditorScreen> createState() => _ScanEditorScreenState();
}

class _ScanEditorScreenState extends State<ScanEditorScreen> {
  ScanSource? _source;

  /// Kırpma görünümünde gösterilen resim (kaynağın ~900 px önizleme kopyası).
  ui.Image? _sourceImage;

  late ScanQuad _quad = widget.initialQuad ?? ScanQuad.full;
  late ScanFilter _filter = widget.initialFilter;
  late int _turns = widget.initialQuarterTurns & 3;

  bool _notDetected = false;
  bool _detecting = false;
  bool _confirming = false;

  // Canlı önizleme: [_previewQuad] + [_previewFilter] için hesaplanmış sonuç.
  ProcessedScan? _preview;
  ui.Image? _previewImage;
  ScanQuad? _previewQuad;
  ScanFilter? _previewFilter;
  Future<void>? _previewJob;
  Timer? _debounce;

  bool get _previewCurrent => _previewQuad == _quad && _previewFilter == _filter;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _sourceImage?.dispose();
    _previewImage?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final source = await widget.source;
      final image = await imageFromRgb(source.previewRgb, source.previewWidth, source.previewHeight);
      if (!mounted) {
        image.dispose();
        return;
      }
      var quad = widget.initialQuad;
      var notDetected = false;
      if (quad == null) {
        quad = await _detectQuietly(source);
        notDetected = quad == null;
      }
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() {
        _source = source;
        _sourceImage = image;
        _quad = quad ?? ScanQuad.full;
        _notDetected = notDetected;
      });
      _refreshPreview();
    } catch (_) {
      if (!mounted) return;
      showMessage(context, AppLocalizations.of(context).convertImageFailed);
      Navigator.of(context).pop();
    }
  }

  static Future<ScanQuad?> _detectQuietly(ScanSource source) async {
    try {
      return await detectDocumentQuad(source);
    } catch (_) {
      return null;
    }
  }

  // ================================================================ Önizleme

  /// Değişiklikten kısa süre sonra önizlemeyi yeniler (sürüklerken her harekette değil).
  void _schedulePreview() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 120), _refreshPreview);
  }

  /// Önizlemeyi güncel ayarlarla yeniler. Aynı anda tek iş çalışır; iş bitince ayarlar
  /// değişmişse en sonuncusuyla bir kez daha çalışır (ara durumlar atlanır).
  Future<void> _refreshPreview() {
    _debounce?.cancel();
    final running = _previewJob;
    if (running != null) return running;
    final job = _runPreview();
    _previewJob = job;
    setState(() {}); // ilerleme göstergesi
    return job.whenComplete(() {
      _previewJob = null;
      if (mounted) setState(() {});
    });
  }

  Future<void> _runPreview() async {
    try {
      // Her tur en güncel ayarı kullanır; ayar değişmediyse döngü biter.
      for (var attempt = 0; attempt < 8 && mounted && !_previewCurrent; attempt++) {
        final source = _source;
        if (source == null) return;
        final quad = _quad, filter = _filter;
        final scan = await previewScan(source, quad: quad, filter: filter);
        final image = await decodeImageBytes(scan.jpegBytes);
        if (!mounted) {
          image.dispose();
          return;
        }
        final old = _previewImage;
        setState(() {
          _preview = scan;
          _previewImage = image;
          _previewQuad = quad;
          _previewFilter = filter;
        });
        old?.dispose();
      }
    } catch (_) {
      // Önizleme üretilemedi: eski önizleme kalır; onaylamak yine mümkündür.
    }
  }

  // ================================================================ İşlemler

  void _onQuadChanged(ScanQuad quad) {
    setState(() {
      _quad = quad;
      _notDetected = false;
    });
    _schedulePreview();
  }

  Future<void> _detect() async {
    final source = _source;
    if (source == null || _detecting) return;
    setState(() => _detecting = true);
    final quad = await _detectQuietly(source);
    if (!mounted) return;
    setState(() {
      _detecting = false;
      _notDetected = quad == null;
      if (quad != null) _quad = quad;
    });
    if (quad != null) _refreshPreview();
  }

  void _fullImage() {
    setState(() {
      _quad = ScanQuad.full;
      _notDetected = false;
    });
    _refreshPreview();
  }

  void _rotate() => setState(() => _turns = (_turns + 1) & 3);

  void _setFilter(ScanFilter filter) {
    if (filter == _filter) return;
    setState(() => _filter = filter);
    _refreshPreview();
  }

  Future<void> _confirm({bool scanNext = false}) async {
    final source = _source;
    if (source == null || _confirming) return;
    setState(() => _confirming = true);
    // Listedeki küçük resim için güncel önizleme (genelde zaten hazırdır).
    for (var i = 0; i < 2 && mounted && !_previewCurrent; i++) {
      await _refreshPreview();
    }
    if (!mounted) return;
    Navigator.of(context).pop(
      ScanEditorResult(
        source: source,
        quad: _quad,
        filter: _filter,
        quarterTurns: _turns,
        preview: _previewCurrent ? _preview : null,
        scanNext: scanNext,
      ),
    );
  }

  // ================================================================ Arayüz

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final ready = _source != null && _sourceImage != null;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): _confirm,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): _confirm,
        const SingleActivator(LogicalKeyboardKey.keyR): _rotate,
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(leading: const CloseButton(), title: Text(l10n.convertEdit)),
          body: Column(
            children: [
              Expanded(
                child: ready
                    ? LayoutBuilder(builder: (context, constraints) => _views(constraints))
                    : const Center(child: CircularProgressIndicator()),
              ),
              _controls(context, enabled: ready),
            ],
          ),
        ),
      ),
    );
  }

  /// Kırpma ve sonuç görünümleri: geniş alanda yan yana, dar (dikey) alanda üst üste.
  Widget _views(BoxConstraints constraints) {
    final crop = _cropView();
    final result = _resultView();
    if (constraints.maxWidth > constraints.maxHeight * 1.1) {
      return Row(
        children: [
          Expanded(child: crop),
          const VerticalDivider(width: 1),
          Expanded(child: result),
        ],
      );
    }
    return Column(
      children: [
        Expanded(flex: 3, child: crop),
        const Divider(height: 1),
        Expanded(flex: 2, child: result),
      ],
    );
  }

  Widget _cropView() {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Stack(
        children: [
          Positioned.fill(
            child: QuadEditor(
              image: _sourceImage!,
              quad: _quad,
              onChanged: _onQuadChanged,
              onChangeEnd: _refreshPreview,
            ),
          ),
          // Kenarlar bulunamadıysa kısa ipucu (köşe sürüklenince kaybolur).
          Positioned(
            left: 12,
            right: 12,
            top: 12,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _notDetected ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Center(
                  child: Material(
                    color: scheme.inverseSurface,
                    borderRadius: BorderRadius.circular(12),
                    elevation: 2,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.info_outline, size: 18, color: scheme.onInverseSurface),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              AppLocalizations.of(context).scanNotDetected,
                              style: TextStyle(color: scheme.onInverseSurface),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _resultView() {
    final scheme = Theme.of(context).colorScheme;
    final image = _previewImage;
    final updating = _previewJob != null || !_previewCurrent;
    Widget content;
    if (image == null) {
      content = const Center(child: CircularProgressIndicator());
    } else {
      final aspect = _turns.isOdd ? image.height / image.width : image.width / image.height;
      content = Center(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(animation), child: child),
          ),
          child: AspectRatio(
            key: ValueKey(_turns),
            aspectRatio: aspect,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [BoxShadow(color: scheme.shadow.withValues(alpha: 0.25), blurRadius: 6)],
              ),
              child: RotatedBox(
                quarterTurns: _turns,
                child: RawImage(image: image, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
              ),
            ),
          ),
        ),
      );
    }
    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: Stack(
        children: [
          Positioned.fill(child: Padding(padding: const EdgeInsets.all(16), child: content)),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: AnimatedOpacity(
              opacity: updating && image != null ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: const LinearProgressIndicator(minHeight: 2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context, {required bool enabled}) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final wide = !WindowSizeClass.fromWidth(MediaQuery.sizeOf(context).width).isCompact;

    Widget tool(IconData icon, String label, VoidCallback? onPressed, {bool busy = false}) {
      final iconWidget = busy
          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(icon);
      if (wide) return TextButton.icon(onPressed: onPressed, icon: iconWidget, label: Text(label));
      return IconButton(tooltip: label, onPressed: onPressed, icon: iconWidget);
    }

    final filterLabels = {
      ScanFilter.original: l10n.scanFilterOriginal,
      ScanFilter.enhanced: l10n.scanFilterEnhanced,
      ScanFilter.grayscale: l10n.scanFilterGrayscale,
      ScanFilter.blackWhite: l10n.scanFilterBlackWhite,
    };

    return Material(
      color: scheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    for (final entry in filterLabels.entries)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(entry.value),
                          selected: _filter == entry.key,
                          onSelected: enabled ? (_) => _setFilter(entry.key) : null,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  tool(Icons.auto_fix_high, l10n.scanAutoDetect, enabled ? _detect : null, busy: _detecting),
                  tool(Icons.fullscreen, l10n.scanFullImage, enabled ? _fullImage : null),
                  tool(Icons.rotate_right, l10n.scanRotate, enabled ? _rotate : null),
                  const Spacer(),
                  if (widget.offerScanNext) ...[
                    IconButton.filledTonal(
                      tooltip: l10n.convertAddScan,
                      onPressed: enabled && !_confirming ? () => _confirm(scanNext: true) : null,
                      icon: const Icon(Icons.add_a_photo_outlined),
                    ),
                    const SizedBox(width: 8),
                  ],
                  FilledButton.icon(
                    onPressed: enabled && !_confirming ? _confirm : null,
                    icon: _confirming
                        ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.check),
                    label: Text(l10n.actionDone),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
