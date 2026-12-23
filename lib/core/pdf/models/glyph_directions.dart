/// PDFium'un bir sayfadaki karakterler için bildirdiği okuma yönleri.
///
/// Dizinler, boşluk OLMAYAN karakterlerin metin sırasıdır (UTF-16 birimi başına bir öğe).
class GlyphDirections {
  const GlyphDirections(this.turns, {this.actualTextRuns = const []});

  static const none = GlyphDirections([]);

  /// Saat yönünde çeyrek dönüş (0 = soldan sağa, 1 = yukarıdan aşağı), sayfanın kendi
  /// dönüşünden bağımsız.
  final List<int> turns;

  /// Metni `/ActualText` ile verilen nesnelerin karakterleri ([start], bitiş hariç [end]).
  /// PDFium bunların kutusunu yönüne bakmadan sayfanın enine böler.
  final List<({int start, int end})> actualTextRuns;
}
