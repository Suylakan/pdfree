import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// RGB (3 bayt/piksel) pikselleri ekranda çizilebilir bir resme çevirir.
/// RGBA dönüşümü arka plan isolate'ında yapılır.
Future<ui.Image> imageFromRgb(Uint8List rgb, int width, int height) async {
  final rgba = await Isolate.run(() => rgbToRgba(rgb));
  final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
  final descriptor = ui.ImageDescriptor.raw(buffer, width: width, height: height, pixelFormat: ui.PixelFormat.rgba8888);
  try {
    final codec = await descriptor.instantiateCodec();
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  } finally {
    descriptor.dispose();
    buffer.dispose();
  }
}

/// JPEG/PNG baytlarını çözer (Flutter motorunun arka plan iş parçacığında).
Future<ui.Image> decodeImageBytes(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// RGB → RGBA (opak).
Uint8List rgbToRgba(Uint8List rgb) {
  final count = rgb.length ~/ 3;
  final out = Uint8List(count * 4);
  for (var i = 0, j = 0; i < count * 3; i += 3, j += 4) {
    out[j] = rgb[i];
    out[j + 1] = rgb[i + 1];
    out[j + 2] = rgb[i + 2];
    out[j + 3] = 255;
  }
  return out;
}
