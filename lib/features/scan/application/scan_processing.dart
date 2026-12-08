import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'scan_detect.dart';
import 'scan_models.dart';
import 'scan_pixels.dart';

export 'scan_models.dart';

/// Belge dörtgenini bulur; emin değilse null. Önizleme kopyası üzerinde,
/// arka plan isolate'ında çalışır.
Future<ScanQuad?> detectDocumentQuad(ScanSource source) {
  final rgb = source.previewRgb;
  final w = source.previewWidth, h = source.previewHeight;
  return Isolate.run(() => detectQuadFromRgb(rgb, w, h));
}

/// Tam çözünürlükte: perspektif düzeltme + döndürme + filtre + JPEG.
/// Çıktı kenarı en çok [maxSide] piksel olur.
Future<ProcessedScan> processScan(
  ScanSource source, {
  required ScanQuad quad,
  required ScanFilter filter,
  int quarterTurns = 0,
  int maxSide = 2400,
  int jpegQuality = 85,
}) {
  final rgb = source.rgb;
  final w = source.width, h = source.height;
  return Isolate.run(
      () => _run(rgb, w, h, quad, filter, quarterTurns, maxSide, jpegQuality));
}

/// Aynı hat, ~900 px önizleme kopyası üzerinde (kalite 80).
Future<ProcessedScan> previewScan(
  ScanSource source, {
  required ScanQuad quad,
  required ScanFilter filter,
  int quarterTurns = 0,
}) {
  final rgb = source.previewRgb;
  final w = source.previewWidth, h = source.previewHeight;
  return Isolate.run(
      () => _run(rgb, w, h, quad, filter, quarterTurns, 900, 80));
}

ProcessedScan _run(Uint8List rgb, int w, int h, ScanQuad quad,
    ScanFilter filter, int quarterTurns, int maxSide, int quality) {
  final corners = quad.corners;
  final size = outputSize(corners, w, h, maxSide);
  var pix = warpQuad(rgb, w, h, corners, size.w, size.h);
  final rot = rotateQuarter(pix, size.w, size.h, quarterTurns);
  pix = rot.rgb;
  final ow = rot.w, oh = rot.h;
  switch (filter) {
    case ScanFilter.original:
      break;
    case ScanFilter.enhanced:
      applyEnhanced(pix, ow, oh);
    case ScanFilter.grayscale:
      applyGrayscale(pix, ow * oh);
    case ScanFilter.blackWhite:
      applyBlackWhite(pix, ow, oh);
  }
  final image = img.Image.fromBytes(
    width: ow,
    height: oh,
    bytes: pix.buffer,
    numChannels: 3,
  );
  // Renkli çıktıda 4:2:0 (küçük dosya); gri/siyah-beyazda 4:4:4 (halka az).
  final color = filter == ScanFilter.original || filter == ScanFilter.enhanced;
  final jpg = img.JpegEncoder(quality: quality).encode(image,
      chroma: color ? img.JpegChroma.yuv420 : img.JpegChroma.yuv444);
  return ProcessedScan(jpg, ow, oh);
}
