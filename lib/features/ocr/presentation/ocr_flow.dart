import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/layout/adaptive_panel.dart';
import '../../../core/layout/progress_dialog.dart';
import '../../../core/ocr/paddle_ocr_engine.dart';
import '../../../core/pdf/models/page_overlay.dart';
import '../../../core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import '../../../l10n/app_localizations.dart';
import '../../document/application/document_controller.dart';
import '../../document/presentation/inline_edits.dart';
import '../../document/presentation/save_flow.dart';
import '../application/document_ocr.dart';

enum OcrScope { withoutText, current, all }

/// "Metni tanı (OCR)": sayfalar cihazda okunur, sonuç görünmez metin katmanı olarak
/// belgeye eklenir (geri alınabilir). Kaydedince belge aranabilir / kopyalanabilir olur.
///
/// [scope] verilirse seçenek sorulmaz (ör. resimlerden PDF oluşturduktan hemen sonra).
Future<void> recognizeDocumentText(WidgetRef ref, BuildContext context, {required int currentPage, OcrScope? scope}) async {
  final controller = ref.read(documentControllerProvider.notifier);
  if (controller.session == null || ref.read(documentControllerProvider).busy != null) return;
  finishInlineEdits(ref);
  final session = controller.session!;
  final l10n = AppLocalizations.of(context);
  final page = currentPage.clamp(1, session.pageCount);
  final chosen = scope ??
      await showAdaptivePanel<OcrScope>(
        context,
        builder: (context, asSheet) => _OcrOptionsPanel(asSheet: asSheet, currentPage: page, pageCount: session.pageCount),
      );
  if (chosen == null || !context.mounted) return;

  final message = ValueNotifier<String>(l10n.ocrPreparing);
  final progress = ValueNotifier<double?>(null);
  final cancelled = ValueNotifier<bool>(false);
  Map<String, List<OcrTextLine>>? results;
  try {
    results = await controller.runExclusiveSave(() async {
      final current = controller.session;
      final viewDoc = current == null ? null : ref.read(pdfrxEngineProvider).viewDocument(current.viewId);
      if (current == null || viewDoc == null || !context.mounted) return null;
      return runWithProgressDialog<Map<String, List<OcrTextLine>>>(
        context,
        message: message,
        progress: progress,
        cancelled: cancelled,
        task: () async {
          final ids = switch (chosen) {
            OcrScope.withoutText => await pagesWithoutText(
              viewDoc,
              current,
              shouldStop: () => cancelled.value,
              onProgress: (done, total) => progress.value = done / total,
            ),
            OcrScope.current => [current.pages[page - 1].id],
            OcrScope.all => [for (final p in current.pages) p.id],
          };
          if (ids.isEmpty) return const {};
          message.value = l10n.ocrProgress(1, ids.length);
          progress.value = 0;
          return recognizePages(
            viewDocument: viewDoc,
            session: current,
            pageIds: ids,
            engine: ref.read(ocrEngineProvider),
            shouldStop: () => cancelled.value,
            onProgress: (done, total) {
              progress.value = done / total;
              if (done < total) message.value = l10n.ocrProgress(done + 1, total);
            },
          );
        },
      );
    });
  } on OcrCancelled {
    return;
  } catch (error) {
    debugPrint('OCR başarısız: $error');
    if (context.mounted) showMessage(context, l10n.ocrFailed);
    return;
  } finally {
    message.dispose();
    progress.dispose();
    cancelled.dispose();
  }
  if (results == null || !context.mounted) return;
  if (results.isEmpty) {
    showMessage(context, chosen == OcrScope.withoutText ? l10n.ocrAllHaveText : l10n.ocrNothing);
    return;
  }
  final lines = results.values.fold<int>(0, (n, l) => n + l.length);
  if (lines == 0) {
    showMessage(context, l10n.ocrNothing);
    return;
  }
  controller.applyOcr(results);
  final pages = results.values.where((l) => l.isNotEmpty).length;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(l10n.ocrDone(pages, lines)),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        persist: false, // eylemli bildirim varsayılan olarak hiç kapanmıyor
        action: SnackBarAction(
          label: l10n.ocrShowText,
          onPressed: () {
            if (context.mounted) showDocumentText(ref, context);
          },
        ),
      ),
    );
}

/// Ekranda gösterilecek en fazla karakter (çok uzun metin arayüzü yavaşlatmasın);
/// "Tümünü kopyala" her zaman metnin tamamını kopyalar.
const _kMaxShownChars = 100000;

/// Belgenin metnini gösterir (seçilebilir) ve tümünü kopyalamayı sunar. Kaydedilmemiş
/// OCR sonucu ve satır düzenlemeleri de dahildir.
Future<void> showDocumentText(WidgetRef ref, BuildContext context) async {
  final controller = ref.read(documentControllerProvider.notifier);
  if (controller.session == null || ref.read(documentControllerProvider).busy != null) return;
  finishInlineEdits(ref);
  final session = controller.session!;
  final l10n = AppLocalizations.of(context);
  final viewDoc = ref.read(pdfrxEngineProvider).viewDocument(session.viewId);
  final message = ValueNotifier<String>(l10n.documentTextLoading);
  final progress = ValueNotifier<double?>(null);
  final cancelled = ValueNotifier<bool>(false);
  final String? loaded;
  try {
    // Tek işlem olarak: pencere kapatma ve "Aç" bunun bitmesini bekler.
    loaded = await controller.runExclusiveSave(
      () => runWithProgressDialog<String>(
        context,
        message: message,
        progress: progress,
        cancelled: session.pageCount > 20 ? cancelled : null,
        task: () => documentText(
          session,
          pageHeader: l10n.ocrPageHeader,
          shouldStop: () => cancelled.value,
          pageText: viewDoc == null
              ? null
              : (i) async {
                  progress.value = i / session.pageCount;
                  return i < viewDoc.pages.length ? editedPageText(viewDoc.pages[i], session.pages[i]) : '';
                },
        ),
      ),
    );
  } catch (error) {
    debugPrint('Metin alınamadı: $error');
    if (context.mounted) showMessage(context, l10n.documentTextEmpty);
    return;
  } finally {
    message.dispose();
    progress.dispose();
  }
  final stopped = cancelled.value;
  cancelled.dispose();
  if (loaded == null || stopped || !context.mounted) return;
  final text = loaded;
  if (text.isEmpty) {
    showMessage(context, l10n.documentTextEmpty);
    return;
  }
  final truncated = text.length > _kMaxShownChars;
  final shown = truncated ? text.substring(0, _kMaxShownChars) : text;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
            child: Row(
              children: [
                Expanded(child: Text(l10n.ocrTextTitle, style: Theme.of(context).textTheme.titleMedium)),
                TextButton.icon(
                  icon: const Icon(Icons.copy_all_outlined),
                  label: Text(l10n.ocrCopy),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: text));
                    if (context.mounted) showMessage(context, l10n.ocrCopied);
                  },
                ),
              ],
            ),
          ),
          if (truncated)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(l10n.documentTextTruncated, style: Theme.of(context).textTheme.bodySmall),
            ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              controller: scroll,
              padding: const EdgeInsets.all(20),
              child: SelectableText(shown, style: const TextStyle(height: 1.4)),
            ),
          ),
        ],
      ),
    ),
  );
}

class _OcrOptionsPanel extends StatefulWidget {
  const _OcrOptionsPanel({required this.asSheet, required this.currentPage, required this.pageCount});

  final bool asSheet;
  final int currentPage;
  final int pageCount;

  @override
  State<_OcrOptionsPanel> createState() => _OcrOptionsPanelState();
}

class _OcrOptionsPanelState extends State<_OcrOptionsPanel> {
  OcrScope _scope = OcrScope.withoutText;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AdaptivePanel(
      asSheet: widget.asSheet,
      title: l10n.ocrTitle,
      icon: Icons.find_in_page_outlined,
      actionLabel: l10n.ocrRun,
      onAction: () => Navigator.pop(context, _scope),
      children: [
        Text(l10n.ocrHint, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        RadioGroup<OcrScope>(
          groupValue: _scope,
          onChanged: (value) {
            if (value != null) setState(() => _scope = value);
          },
          child: Column(
            children: [
              RadioListTile<OcrScope>(value: OcrScope.withoutText, title: Text(l10n.ocrPagesWithoutText)),
              RadioListTile<OcrScope>(value: OcrScope.current, title: Text(l10n.ocrCurrentPage(widget.currentPage))),
              RadioListTile<OcrScope>(
                value: OcrScope.all,
                title: Text(l10n.ocrAllPages(widget.pageCount)),
                subtitle: Text(l10n.ocrAllPagesHint),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
