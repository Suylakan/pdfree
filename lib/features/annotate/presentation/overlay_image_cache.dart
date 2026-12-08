import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/pdf/models/page_overlay.dart';
import '../../document/application/document_controller.dart';

/// Ekranda çizim için resim çözünürlüğü üst sınırı (uzun kenar, piksel).
/// Kaydetmede bu sınır yoktur; PDF'e asıl resim gömülür.
const int maxOverlayDisplaySide = 2048;

/// Sayfaya eklenen resimlerin ekranda çizilmek üzere çözülmüş hâlleri.
///
/// Her resim bir kez, ekran boyutunda çözülür ve tüm sayfalarda/yakınlaştırmalarda
/// paylaşılır. Önbellek açık belgeye bağlıdır: belge değişince/kapanınca atılır.
class OverlayImageCache extends ChangeNotifier {
  final Map<String, ui.Image> _images = {};
  final Set<String> _pending = {};

  /// Oturumda hâlâ bulunan resim kimlikleri (null = bilinmiyor, hepsi tutulur).
  Set<String>? _live;
  bool _disposed = false;

  ui.Image? imageFor(String assetId, ImageAsset asset) {
    if (_disposed) return null;
    final image = _images[assetId];
    if (image != null) return image;
    if (_pending.add(assetId)) _decode(assetId, asset);
    return null;
  }

  /// Oturumda artık bulunmayan (ör. eklemesi geri alınan) resimleri bellekten atar.
  void retainOnly(Iterable<String> assetIds) {
    if (_disposed) return;
    final live = assetIds.toSet();
    _live = live;
    _images.removeWhere((id, image) {
      if (live.contains(id)) return false;
      image.dispose();
      return true;
    });
  }

  /// Uzun kenarı [maxOverlayDisplaySide]'ı aşan resim, en-boy oranı korunarak küçültülür.
  @visibleForTesting
  static ui.TargetImageSize displaySizeFor(int width, int height) {
    if (width <= maxOverlayDisplaySide && height <= maxOverlayDisplaySide) return const ui.TargetImageSize();
    // Tek kenar verilince diğeri orana göre hesaplanır.
    return width >= height
        ? const ui.TargetImageSize(width: maxOverlayDisplaySide)
        : const ui.TargetImageSize(height: maxOverlayDisplaySide);
  }

  Future<void> _decode(String assetId, ImageAsset asset) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(asset.bytes);
      final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: displaySizeFor);
      final frame = await codec.getNextFrame();
      codec.dispose();
      // Bu arada önbellek atıldıysa ya da resim oturumdan çıktıysa saklama.
      if (_disposed || !(_live?.contains(assetId) ?? true)) {
        frame.image.dispose();
        return;
      }
      _images.remove(assetId)?.dispose();
      _images[assetId] = frame.image;
      notifyListeners();
    } catch (_) {
      // Çözülemeyen resim çizilmez; kaydetmede yine de gömülmeye çalışılır.
    } finally {
      _pending.remove(assetId);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
    _pending.clear();
    super.dispose();
  }
}

/// Widget'lar değişiklikleri `ListenableBuilder` ile dinler.
///
/// Açık belgeye bağlıdır: başka belge açılınca, kaydedip yeniden yükleyince ya da
/// belge kapanınca yeniden kurulur ve eski resimler bellekten atılır.
final overlayImageCacheProvider = Provider<OverlayImageCache>((ref) {
  ref.watch(editSessionProvider.select((s) => s?.viewId));
  final cache = OverlayImageCache();
  ref.onDispose(cache.dispose);
  ref.listen(
    editSessionProvider.select((s) => s?.images),
    (_, images) => cache.retainOnly(images?.keys ?? const <String>[]),
    fireImmediately: true,
  );
  return cache;
});
