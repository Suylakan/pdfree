import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../core/files/safe_file_writer.dart';
import '../../../core/layout/adaptive_panel.dart';
import '../../../core/pdf/export/export_plan.dart';
import '../../../core/utils/file_names.dart';
import '../../../core/utils/format.dart';
import '../../../l10n/app_localizations.dart';
import '../../document/application/document_controller.dart';
import '../../document/domain/edit_session.dart';
import '../../document/presentation/save_flow.dart';
import '../application/compression_outcome.dart';

/// "PDF'i sıkıştır": seviye seçilir, belge (tüm düzenlemeleriyle) sıkıştırılmış
/// geçici bir kopyaya yazılır ve küçüldüyse YENİ bir dosya olarak kaydettirilir.
///
/// Açık belge ve orijinal dosya değişmez; hiçbir şeyin üzerine yazılmaz.
Future<void> compressDocument(WidgetRef ref, BuildContext context) async {
  final controller = ref.read(documentControllerProvider.notifier);
  if (controller.session == null || ref.read(documentControllerProvider).busy != null) return;

  final level = await showAdaptivePanel<CompressionLevel>(
    context,
    builder: (context, asSheet) => _CompressOptionsPanel(asSheet: asSheet),
  );
  if (level == null || !context.mounted) return;

  await controller.runExclusiveSave<void>(() => _compress(controller, context, level));
}

/// Sıkıştırmanın kendisi; [DocumentController.runExclusiveSave] içinde çalışır.
Future<void> _compress(DocumentController controller, BuildContext context, CompressionLevel level) async {
  final session = controller.session;
  if (session == null || !context.mounted) return;
  final l10n = AppLocalizations.of(context);
  final fileName = '${exportBaseName(session.primary.fileName)} (sıkıştırılmış).pdf';
  Directory? staging;
  String? temp;
  try {
    // Geçici dosya yalnızca bu kullanıcıya açık özel bir klasörde hazırlanır.
    final work = staging = await Directory.systemTemp.createTemp('pdfree-');
    if (!context.mounted) return;
    final compressed = temp = await runWithProgress<String>(context, l10n.compressing, (progress) async {
      var active = true; // pencere kapandıktan sonra gelen bildirim yok sayılır
      try {
        return await controller.exportToTemp(
          nearPath: p.join(work.path, fileName),
          compression: level,
          onProgress: (value) {
            if (active) progress.value = value;
          },
        );
      } finally {
        active = false;
      }
    });
    final outcome = CompressionOutcome(before: session.primary.fileSize, after: await File(compressed).length());
    if (!context.mounted) return;
    // Karşılaştırma yalnızca belge dosyadakiyle aynıysa anlamlı: birleştirilmiş, sayfa
    // silinmiş ya da içerik eklenmiş belgede çıktı farklı bir belgedir.
    final comparable = session.isUnmodified;

    if (comparable && !outcome.isWorthwhile) {
      await showDialog<void>(context: context, builder: (_) => const _NoGainDialog());
      return;
    }
    final save = await showDialog<bool>(
      context: context,
      builder: (_) => _ResultDialog(outcome: outcome, comparable: comparable, unprotectedCopy: _losesEncryption(session)),
    );
    if (save != true || !context.mounted) return;
    final uri = await saveFileWithPicker(path: compressed, fileName: fileName);
    if (uri != null && context.mounted) showMessage(context, l10n.exportedMessage(displayNameOf(uri, fileName)));
  } catch (error) {
    debugPrint('Sıkıştırılamadı: $error');
    if (context.mounted) showMessage(context, l10n.saveFailed);
  } finally {
    if (temp != null) await SafeFileWriter.discard(temp);
    if (staging != null) await _deleteQuietly(staging);
  }
}

/// Belgede şifreli bir kaynak var ama çıktı şifresiz mi? (Kaydetmedeki uyarının aynısı.)
bool _losesEncryption(EditSession session) =>
    !session.isProtected && session.sources.values.any((source) => source.isEncrypted);

Future<void> _deleteQuietly(Directory dir) async {
  try {
    if (await dir.exists()) await dir.delete(recursive: true);
  } on FileSystemException {
    // Silinemezse sorun değil; klasör yalnızca bu kullanıcıya açıktır.
  }
}

/// Sıkıştırma seviyesi seçimi (varsayılan: dengeli).
class _CompressOptionsPanel extends StatefulWidget {
  const _CompressOptionsPanel({required this.asSheet});

  final bool asSheet;

  @override
  State<_CompressOptionsPanel> createState() => _CompressOptionsPanelState();
}

class _CompressOptionsPanelState extends State<_CompressOptionsPanel> {
  CompressionLevel _level = CompressionLevel.balanced;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final options = [
      (CompressionLevel.high, l10n.compressHigh, l10n.compressHighHint),
      (CompressionLevel.balanced, l10n.compressBalanced, l10n.compressBalancedHint),
      (CompressionLevel.small, l10n.compressSmall, l10n.compressSmallHint),
    ];
    return AdaptivePanel(
      asSheet: widget.asSheet,
      title: l10n.compressTitle,
      icon: Icons.compress,
      actionLabel: l10n.compressAction,
      onAction: () => Navigator.pop(context, _level),
      children: [
        RadioGroup<CompressionLevel>(
          groupValue: _level,
          onChanged: (value) {
            if (value != null) setState(() => _level = value);
          },
          child: Column(
            children: [
              for (final (level, title, hint) in options)
                RadioListTile<CompressionLevel>(
                  value: level,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  title: Text(title),
                  subtitle: Text(hint),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Sonuç: "2,4 MB → 1,1 MB (%54 küçüldü)" ve "Sıkıştırılmış kopyayı kaydet".
class _ResultDialog extends StatelessWidget {
  const _ResultDialog({required this.outcome, required this.comparable, required this.unprotectedCopy});

  final CompressionOutcome outcome;

  /// Önce / sonra boyutları karşılaştırılabilir mi? (Belge düzenlenmediyse.)
  final bool comparable;

  /// Kaynak şifreliydi ama kopya şifresiz olacak: uyarı gösterilir.
  final bool unprotectedCopy;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    return AlertDialog(
      icon: const Icon(Icons.compress),
      title: Text(l10n.compressTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            comparable
                ? l10n.compressResult(
                    formatBytes(outcome.before, locale: locale),
                    formatBytes(outcome.after, locale: locale),
                    outcome.savedPercent,
                  )
                : l10n.compressResultSize(formatBytes(outcome.after, locale: locale)),
            style: theme.textTheme.titleMedium,
          ),
          if (unprotectedCopy) ...[
            const SizedBox(height: 12),
            Text(l10n.saveEncryptedWarning, style: TextStyle(color: theme.colorScheme.error)),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.actionCancel)),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.compressSaveAs),
        ),
      ],
    );
  }
}

/// Belirgin küçülme yok: yeni dosya önerilmez.
class _NoGainDialog extends StatelessWidget {
  const _NoGainDialog();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      icon: const Icon(Icons.check_circle_outline),
      title: Text(l10n.compressTitle),
      content: Text(l10n.compressNoGain),
      actions: [
        FilledButton(autofocus: true, onPressed: () => Navigator.pop(context), child: Text(l10n.actionClose)),
      ],
    );
  }
}
