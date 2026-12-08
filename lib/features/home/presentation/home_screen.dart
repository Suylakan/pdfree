import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';

import '../../../core/files/file_picker_service.dart';
import '../../../core/layout/breakpoints.dart';
import '../../../l10n/app_localizations.dart';
import '../../document/presentation/open_pdf_flow.dart';
import '../../document/presentation/widgets/pdf_drop_target.dart';
import '../../settings/presentation/settings_menu_button.dart';
import '../application/recent_files_controller.dart';
import '../domain/recent_file.dart';
import 'widgets/recent_file_tile.dart';

/// Ana ekran: büyük "PDF Aç" butonu ve son açılan dosyalar.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final recent = ref.watch(recentFilesControllerProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = WindowSizeClass.fromWidth(constraints.maxWidth).isCompact;
        return Scaffold(
          appBar: AppBar(
            title: const _Logo(),
            actions: const [SettingsMenuButton(), SizedBox(width: 4)],
          ),
          // Telefonda buton altta, başparmağın ulaşabileceği yerde.
          floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
          floatingActionButton: compact
              ? FloatingActionButton.extended(
                  onPressed: () => openPdf(ref, context),
                  icon: const Icon(Icons.file_open_outlined),
                  label: Text(l10n.homeOpenPdf),
                )
              : null,
          body: PdfDropTarget(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(child: _Hero(compact: compact)),
                    SliverToBoxAdapter(child: _Tools(compact: compact)),
                    SliverToBoxAdapter(
                      child: _RecentHeader(
                        canClear: recent.value?.isNotEmpty ?? false,
                        onClear: () => ref.read(recentFilesControllerProvider.notifier).clear(),
                      ),
                    ),
                    switch (recent) {
                      AsyncData(:final value) when value.isEmpty => SliverToBoxAdapter(
                        child: _EmptyRecent(message: l10n.homeNoRecentFiles),
                      ),
                      AsyncData(:final value) => _RecentList(files: value),
                      AsyncError() => SliverToBoxAdapter(child: _EmptyRecent(message: l10n.homeNoRecentFiles)),
                      _ => const SliverToBoxAdapter(
                        child: Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
                      ),
                    },
                    // FAB son öğeyi örtmesin
                    SliverToBoxAdapter(child: SizedBox(height: compact ? 96 : 32)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.picture_as_pdf_rounded, color: scheme.primary),
        const SizedBox(width: 8),
        Text(AppLocalizations.of(context).appTitle, style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    );
  }
}

/// Üst karşılama alanı. Geniş ekranda büyük "PDF Aç" butonu burada.
class _Hero extends ConsumerWidget {
  const _Hero({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, compact ? 8 : 40, 16, compact ? 8 : 24),
      child: Card.filled(
        color: scheme.primaryContainer.withValues(alpha: 0.45),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 24, vertical: compact ? 20 : 40),
          child: Column(
            children: [
              Icon(Icons.description_outlined, size: compact ? 40 : 64, color: scheme.primary),
              const SizedBox(height: 12),
              Text(
                l10n.homeTagline,
                textAlign: TextAlign.center,
                style: (compact ? theme.textTheme.titleMedium : theme.textTheme.titleLarge)?.copyWith(
                  color: scheme.onPrimaryContainer,
                ),
              ),
              if (!compact) ...[
                const SizedBox(height: 28),
                FilledButton.icon(
                  onPressed: () => openPdf(ref, context),
                  icon: const Icon(Icons.file_open_outlined),
                  label: Text(l10n.homeOpenPdf),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(240, 60),
                    textStyle: theme.textTheme.titleMedium,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                ),
                if (PdfDropTarget.isSupported) ...[
                  const SizedBox(height: 12),
                  Text(
                    '${l10n.homeDropHint}  ·  Ctrl+O',
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Kamera ile tarama yalnızca telefon / tablette.
bool get _canScan => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// Belge açmadan kullanılan araçlar: resimlerden PDF ve belge tarama.
class _Tools extends StatelessWidget {
  const _Tools({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tiles = [
      if (_canScan)
        _ToolCard(
          icon: Icons.document_scanner_outlined,
          title: l10n.homeScan,
          subtitle: l10n.homeScanHint,
          onTap: () => context.push(AppRoutes.scan),
        ),
      _ToolCard(
        icon: Icons.photo_library_outlined,
        title: l10n.homeImagesToPdf,
        subtitle: l10n.homeImagesToPdfHint,
        onTap: () => context.push(AppRoutes.convert),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: compact
          ? Column(children: [for (final t in tiles) Padding(padding: const EdgeInsets.only(bottom: 8), child: t)])
          : Row(
              children: [
                for (var i = 0; i < tiles.length; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(child: tiles[i]),
                ],
              ],
            ),
    );
  }
}

class _ToolCard extends StatelessWidget {
  const _ToolCard({required this.icon, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card.outlined(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: scheme.secondaryContainer,
                child: Icon(icon, color: scheme.onSecondaryContainer),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentHeader extends StatelessWidget {
  const _RecentHeader({required this.canClear, required this.onClear});

  final bool canClear;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 12, 4),
      child: Row(
        children: [
          Expanded(child: Text(l10n.homeRecentFiles, style: Theme.of(context).textTheme.titleMedium)),
          if (canClear)
            IconButton(tooltip: l10n.homeClearRecent, icon: const Icon(Icons.delete_sweep_outlined), onPressed: onClear),
        ],
      ),
    );
  }
}

class _EmptyRecent extends StatelessWidget {
  const _EmptyRecent({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Column(
        children: [
          Icon(Icons.history, size: 40, color: theme.colorScheme.outline),
          const SizedBox(height: 8),
          Text(message, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _RecentList extends ConsumerWidget {
  const _RecentList({required this.files});

  final List<RecentFile> files;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copies = ref.watch(pickerCopiesProvider);
    return SliverList.builder(
      itemCount: files.length,
      itemBuilder: (context, index) {
        final file = files[index];
        return RecentFileTile(
          file: file,
          // Mobil seçici kopyasının klasörü uygulamanın özel önbelleğidir: gösterme.
          showLocation: !copies.isCopy(file.path),
          onOpen: () => openPdf(ref, context, path: file.path, fromRecent: true),
          onRemove: () => ref.read(recentFilesControllerProvider.notifier).remove(file.path),
        );
      },
    );
  }
}
