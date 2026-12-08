import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfree/core/pdf/models/page_overlay.dart';
import 'package:pdfree/features/annotate/presentation/overlay_image_cache.dart';

/// Eklenen resimlerin ekranda çizilmek üzere çözülmesi (bellek sınırı ve temizlik).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ImageAsset pngAsset(int width, int height) => ImageAsset(
    bytes: img.encodePng(img.Image(width: width, height: height)),
    isJpeg: false,
    pixelWidth: width,
    pixelHeight: height,
  );

  Future<void> nextNotification(OverlayImageCache cache) {
    final done = Completer<void>();
    void listener() {
      if (!done.isCompleted) done.complete();
    }

    cache.addListener(listener);
    return done.future.timeout(const Duration(seconds: 10)).whenComplete(() => cache.removeListener(listener));
  }

  test('ekran boyutu: uzun kenar sınırı aşılırsa oran korunarak küçültülür', () {
    final wide = OverlayImageCache.displaySizeFor(4000, 3000);
    expect((wide.width, wide.height), (maxOverlayDisplaySide, null));
    final tall = OverlayImageCache.displaySizeFor(1000, 3000);
    expect((tall.width, tall.height), (null, maxOverlayDisplaySide));
    final small = OverlayImageCache.displaySizeFor(maxOverlayDisplaySide, 100);
    expect((small.width, small.height), (null, null), reason: 'küçük resim asıl boyutunda kalır');
  });

  test('büyük resim ekran boyutunda çözülür; oturumdan çıkınca bellekten atılır', () async {
    final cache = OverlayImageCache();
    addTearDown(cache.dispose);
    final asset = pngAsset(3000, 100);
    cache.retainOnly(['a']);

    expect(cache.imageFor('a', asset), isNull, reason: 'ilk istekte çözme başlar');
    await nextNotification(cache);
    final image = cache.imageFor('a', asset)!;
    expect(image.width, maxOverlayDisplaySide);
    expect(image.height, closeTo(100 * maxOverlayDisplaySide / 3000, 1));

    // Ekleme geri alındı: resim artık oturumda yok.
    cache.retainOnly(const []);
    expect(image.debugDisposed, isTrue);
  });

  test('atıldıktan sonra istek ve süren çözme hata vermez', () async {
    final cache = OverlayImageCache();
    final asset = pngAsset(8, 8);
    expect(cache.imageFor('a', asset), isNull);
    cache.dispose(); // çözme sürerken belge kapandı
    expect(cache.imageFor('a', asset), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
}
