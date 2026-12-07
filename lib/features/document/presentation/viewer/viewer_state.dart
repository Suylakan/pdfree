import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

/// Düzenleyici ekranının görüntüleme durumu (geçerli sayfa, yakınlaştırma).
///
/// Bu yalnızca ekrana ait geçici durumdur, belge verisi değildir; bu yüzden
/// Riverpod yerine ekranın kendi ömrüne bağlı tutulur.
class ViewerState {
  ViewerState() : controller = PdfViewerController();

  final PdfViewerController controller;

  /// Görünen sayfa (1 tabanlı). Belge yüklenene kadar null.
  final ValueNotifier<int?> currentPage = ValueNotifier<int?>(null);

  bool get isReady => controller.isReady;

  Future<void> goToPage(int pageNumber) async {
    if (!isReady) return;
    final clamped = pageNumber.clamp(1, controller.pageCount);
    await controller.goToPage(pageNumber: clamped, anchor: PdfPageAnchor.top);
  }

  Future<void> zoomIn() async {
    if (isReady) await controller.zoomUp();
  }

  Future<void> zoomOut() async {
    if (isReady) await controller.zoomDown();
  }

  /// Geçerli sayfayı genişliğe sığdırır.
  Future<void> fitPage() async {
    if (!isReady) return;
    final fits = controller.calcFitZoomMatrices();
    if (fits.isNotEmpty) await controller.goTo(fits.first.matrix);
  }

  void dispose() => currentPage.dispose();
}
