import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/files/pdf_file_validator.dart';
import '../../../../l10n/app_localizations.dart';
import '../open_pdf_flow.dart';

/// Masaüstünde pencereye PDF sürükleyip bırakarak açma.
///
/// Mobilde (ve testlerde) hiçbir şey yapmaz, yalnızca [child]'ı gösterir.
class PdfDropTarget extends ConsumerStatefulWidget {
  const PdfDropTarget({required this.child, this.onPdfDropped, super.key});

  final Widget child;

  /// Verilirse bırakılan PDF açılmak yerine buna iletilir (ör. birleştirme).
  final ValueChanged<String>? onPdfDropped;

  static bool get isSupported => !_isTest && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
  static final bool _isTest = Platform.environment.containsKey('FLUTTER_TEST');

  @override
  ConsumerState<PdfDropTarget> createState() => _PdfDropTargetState();
}

class _PdfDropTargetState extends ConsumerState<PdfDropTarget> {
  bool _dragging = false;

  /// Bu hedefin sayfası en üstteki sayfa mı? (son build'de hesaplanır)
  bool _enabled = true;

  void _setDragging(bool value) {
    if (mounted && _dragging != value) setState(() => _dragging = value);
  }

  void _onDone(DropDoneDetails details) {
    _setDragging(false);
    // Üstü örtülmüş sayfanın hedefi bırakmayı işlemez (çift işlem olmasın).
    if (!mounted || !_enabled) return;
    final paths = details.files.map((f) => f.path).where((p) => p.isNotEmpty).toList();
    final pdf = paths.where(PdfFileValidator.hasPdfExtension).firstOrNull;
    if (pdf == null) {
      if (paths.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).errorDropNotPdf), behavior: SnackBarBehavior.floating),
        );
      }
      return;
    }
    final handler = widget.onPdfDropped;
    if (handler != null) {
      // Birden fazla PDF bırakıldıysa hepsi sırayla eklenir.
      for (final path in paths.where(PdfFileValidator.hasPdfExtension)) {
        handler(path);
      }
      return;
    }
    openPdf(ref, context, path: pdf);
  }

  @override
  Widget build(BuildContext context) {
    if (!PdfDropTarget.isSupported) return widget.child;
    final scheme = Theme.of(context).colorScheme;
    // desktop_drop görünmeyen hedeflere de olay iletir: üstüne başka bir sayfa
    // açılınca (ör. Ana ekranın üstünde düzenleyici) hedef kapatılır. Sayfa
    // durumu değişince bu widget yeniden kurulur ve dinleyici kaldırılır/eklenir.
    _enabled = ModalRoute.isCurrentOf(context) ?? true;
    return DropTarget(
      enable: _enabled,
      onDragEntered: (_) => _setDragging(true),
      onDragExited: (_) => _setDragging(false),
      onDragDone: _onDone,
      child: Stack(
        children: [
          widget.child,
          // Sürükleme sırasında yumuşakça beliren vurgulu çerçeve
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: _dragging && _enabled ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: Container(
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: scheme.primary, width: 3),
                ),
                child: Center(child: Icon(Icons.file_download_outlined, size: 72, color: scheme.primary)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
