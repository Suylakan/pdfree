import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

/// Tek bir sayfanın küçük resmi + sayfa numarası. Seçiliyse vurgulanır.
class PageThumbnail extends StatelessWidget {
  const PageThumbnail({
    required this.document,
    required this.pageNumber,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final PdfDocument document;
  final int pageNumber;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      selected: selected,
      label: '$pageNumber',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            children: [
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: 2.5),
                  ),
                  child: PdfPageView(
                    document: document,
                    pageNumber: pageNumber,
                    // Küçük resim için düşük çözünürlük yeterli; bellek tasarrufu.
                    maximumDpi: 96,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      boxShadow: [BoxShadow(color: scheme.shadow.withValues(alpha: 0.15), blurRadius: 3)],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$pageNumber',
                style: textTheme.labelMedium?.copyWith(
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
