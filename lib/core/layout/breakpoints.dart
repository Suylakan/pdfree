/// Material 3 pencere boyutu sınıfları.
///
/// Yerleşim platforma göre değil genişliğe göre seçilir: dar bir masaüstü
/// penceresi mobil düzeni, geniş bir tablet masaüstü düzenini kullanır.
enum WindowSizeClass {
  /// < 600 dp: telefon. Alt araç çubuğu, paneller alttan açılır.
  compact,

  /// 600–839 dp: küçük tablet / dar pencere. Kenar paneller açılıp kapanır.
  medium,

  /// ≥ 840 dp: masaüstü / geniş tablet. Sol küçük resimler, üst araç çubuğu, sağ panel.
  expanded;

  static const double mediumMin = 600;
  static const double expandedMin = 840;

  static WindowSizeClass fromWidth(double width) {
    if (width >= expandedMin) return WindowSizeClass.expanded;
    if (width >= mediumMin) return WindowSizeClass.medium;
    return WindowSizeClass.compact;
  }

  bool get isCompact => this == WindowSizeClass.compact;
  bool get isExpanded => this == WindowSizeClass.expanded;
}
