import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/pdf/models/page_overlay.dart';

/// Sayfaya eklenen resimlerin ekranda çizilmek üzere çözülmüş hâlleri.
///
/// Her resim bir kez çözülür ve tüm sayfalarda/yakınlaştırmalarda paylaşılır.
class OverlayImageCache extends ChangeNotifier {
  final Map<String, ui.Image> _images = {};
  final Set<String> _pending = {};

  ui.Image? imageFor(String assetId, ImageAsset asset) {
    final image = _images[assetId];
    if (image != null) return image;
    if (_pending.add(assetId)) _decode(assetId, asset);
    return null;
  }

  Future<void> _decode(String assetId, ImageAsset asset) async {
    try {
      final codec = await ui.instantiateImageCodec(asset.bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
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
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
    super.dispose();
  }
}

/// Widget'lar değişiklikleri `ListenableBuilder` ile dinler.
final overlayImageCacheProvider = Provider<OverlayImageCache>((ref) {
  final cache = OverlayImageCache();
  ref.onDispose(cache.dispose);
  return cache;
});
