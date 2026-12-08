import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'scan_pixels.dart';

/// Normalize (0..1) koordinatta bir nokta.
typedef ScanPoint = ({double x, double y});

/// Belgenin dört köşesi; yönü düzeltilmiş görüntünün normalize (0..1)
/// koordinatlarında. Sıra: sol-üst, sağ-üst, sağ-alt, sol-alt (saat yönü).
class ScanQuad {
  const ScanQuad(this.topLeft, this.topRight, this.bottomRight, this.bottomLeft);

  final ScanPoint topLeft, topRight, bottomRight, bottomLeft;

  /// Tüm görüntüyü kapsayan dörtgen.
  static const full = ScanQuad(
    (x: 0.0, y: 0.0),
    (x: 1.0, y: 0.0),
    (x: 1.0, y: 1.0),
    (x: 0.0, y: 1.0),
  );

  List<ScanPoint> get corners => [topLeft, topRight, bottomRight, bottomLeft];

  /// Köşeleri değiştirilmiş kopya (UI sürükleme için).
  ScanQuad copyWith({
    ScanPoint? topLeft,
    ScanPoint? topRight,
    ScanPoint? bottomRight,
    ScanPoint? bottomLeft,
  }) =>
      ScanQuad(
        topLeft ?? this.topLeft,
        topRight ?? this.topRight,
        bottomRight ?? this.bottomRight,
        bottomLeft ?? this.bottomLeft,
      );

  /// Shoelace alanı (normalize birim kare = 1).
  double get area {
    final c = corners;
    var s = 0.0;
    for (var i = 0; i < 4; i++) {
      final a = c[i], b = c[(i + 1) % 4];
      s += a.x * b.y - b.x * a.y;
    }
    return s.abs() / 2;
  }

  /// Dörtgen dışbükey mi (tüm köşelerde çapraz çarpım aynı işaretli)?
  bool get isConvex {
    final c = corners;
    var pos = 0, neg = 0;
    for (var i = 0; i < 4; i++) {
      final a = c[i], b = c[(i + 1) % 4], d = c[(i + 2) % 4];
      final cross = (b.x - a.x) * (d.y - b.y) - (b.y - a.y) * (d.x - b.x);
      if (cross > 1e-12) {
        pos++;
      } else if (cross < -1e-12) {
        neg++;
      } else {
        return false; // dejenere (doğrusal) köşe
      }
    }
    return pos == 4 || neg == 4;
  }

  /// İç açıların (derece) en küçüğü ve en büyüğü; en-boy oranı bilinmediği
  /// için [aspect] (genişlik/yükseklik) ile piksel uzayına çevrilir.
  ({double min, double max}) interiorAngles({double aspect = 1.0}) {
    final c = corners
        .map((p) => (x: p.x * aspect, y: p.y))
        .toList(growable: false);
    var mn = 360.0, mx = 0.0;
    for (var i = 0; i < 4; i++) {
      final p = c[(i + 3) % 4], q = c[i], n = c[(i + 1) % 4];
      final v1x = p.x - q.x, v1y = p.y - q.y;
      final v2x = n.x - q.x, v2y = n.y - q.y;
      final l = math.sqrt(v1x * v1x + v1y * v1y) *
          math.sqrt(v2x * v2x + v2y * v2y);
      if (l == 0) return (min: 0, max: 360);
      final cos = ((v1x * v2x + v1y * v2y) / l).clamp(-1.0, 1.0);
      final a = math.acos(cos) * 180 / math.pi;
      mn = math.min(mn, a);
      mx = math.max(mx, a);
    }
    return (min: mn, max: mx);
  }

  @override
  bool operator ==(Object other) =>
      other is ScanQuad &&
      other.topLeft == topLeft &&
      other.topRight == topRight &&
      other.bottomRight == bottomRight &&
      other.bottomLeft == bottomLeft;

  @override
  int get hashCode => Object.hash(topLeft, topRight, bottomRight, bottomLeft);

  @override
  String toString() => 'ScanQuad($topLeft, $topRight, $bottomRight, $bottomLeft)';
}

enum ScanFilter { original, enhanced, grayscale, blackWhite }

/// İşlenmiş sayfa: PDF'e gömülmeye hazır JPEG baytları.
class ProcessedScan {
  const ProcessedScan(this.jpegBytes, this.width, this.height);

  final Uint8List jpegBytes;
  final int width;
  final int height;
}

/// Çözülmüş kaynak: yönü düzeltilmiş RGB pikseller + küçültülmüş önizleme
/// kopyası. Yalnızca Uint8List/int tutar; isolate'lara gönderilebilir.
class ScanSource {
  const ScanSource.raw({
    required this.width,
    required this.height,
    required this.rgb,
    required this.previewWidth,
    required this.previewHeight,
    required this.previewRgb,
  });

  /// Yönü düzeltilmiş tam çözünürlük (RGB, 3 bayt/piksel).
  final int width, height;
  final Uint8List rgb;

  /// ~900 px kenarlı önizleme kopyası.
  final int previewWidth, previewHeight;
  final Uint8List previewRgb;

  /// Önizleme kopyasının en uzun kenarı.
  static const previewMaxSide = 900;

  /// JPEG/PNG baytlarını arka plan isolate'ında çözer, EXIF yönünü uygular ve
  /// önizleme kopyasını üretir. Geçersiz veride [FormatException] fırlatır.
  static Future<ScanSource> decode(Uint8List bytes) => Isolate.run(() {
        var im = img.decodeImage(bytes);
        if (im == null) {
          throw const FormatException('Görüntü çözülemedi');
        }
        // EXIF yönü piksellere işlenir (telefon fotoğrafları için şart).
        im = img.bakeOrientation(im);
        if (im.hasPalette ||
            im.numChannels != 3 ||
            im.format != img.Format.uint8) {
          im = im.convert(format: img.Format.uint8, numChannels: 3);
        }
        final w = im.width, h = im.height;
        final rgb = im.getBytes(order: img.ChannelOrder.rgb);
        final sc = math.min(1.0, previewMaxSide / math.max(w, h));
        final pw = math.max(1, (w * sc).round());
        final ph = math.max(1, (h * sc).round());
        final prev = sc >= 1.0 ? rgb : boxResize(rgb, w, h, pw, ph, 3);
        return ScanSource.raw(
          width: w,
          height: h,
          rgb: rgb,
          previewWidth: pw,
          previewHeight: ph,
          previewRgb: prev,
        );
      });
}
