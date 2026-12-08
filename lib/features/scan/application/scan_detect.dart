import 'dart:math' as math;
import 'dart:typed_data';

import 'scan_models.dart';
import 'scan_pixels.dart';

/// Kâğıt dörtgenini bulur: bulanıklaştır → Otsu eşiği → en büyük parlak bağlı
/// bileşen → ekstremal izdüşümlerle köşeler → doğrulama. Deterministiktir.
/// [rgb] herhangi bir boyutta olabilir; ~400 px'e küçültülür.
ScanQuad? detectQuadFromRgb(Uint8List rgb, int w, int h) {
  // 1) ~400 px gri kopya.
  final sc = math.min(1.0, 400 / math.max(w, h));
  final dw = math.max(8, (w * sc).round()), dh = math.max(8, (h * sc).round());
  final small = boxResize(rgb, w, h, dw, dh, 3);
  var gray = rgbToGray(small, dw * dh);
  gray = _boxBlur(gray, dw, dh, 2);
  gray = _boxBlur(gray, dw, dh, 2);

  // 2) Otsu eşiği; sınıflar arası fark küçükse (düz doku/gürültü) vazgeç.
  final hist = Int32List(256);
  for (final v in gray) {
    hist[v]++;
  }
  final total = gray.length;
  var sumAll = 0;
  for (var i = 0; i < 256; i++) {
    sumAll += i * hist[i];
  }
  var wB = 0, sumB = 0;
  var bestVar = -1.0;
  var thr = 128;
  var meanLo = 0.0, meanHi = 0.0;
  for (var t = 0; t < 256; t++) {
    wB += hist[t];
    if (wB == 0) continue;
    final wF = total - wB;
    if (wF == 0) break;
    sumB += t * hist[t];
    final mB = sumB / wB, mF = (sumAll - sumB) / wF;
    final v = wB.toDouble() * wF * (mB - mF) * (mB - mF);
    if (v > bestVar) {
      bestVar = v;
      thr = t;
      meanLo = mB;
      meanHi = mF;
    }
  }
  if (meanHi - meanLo < 40) return null;

  // 3) Parlak piksel maskesi ve bağlı bileşenler (4-komşuluk, yığınlı).
  final mask = Uint8List(total);
  for (var i = 0; i < total; i++) {
    mask[i] = gray[i] > thr ? 1 : 0;
  }
  final label = Int32List(total); // 0 = etiketsiz
  final stack = Int32List(total);
  final borderLen = 2 * dw + 2 * dh - 4;
  var bestLabel = 0, bestArea = 0;
  var next = 0;
  for (var s = 0; s < total; s++) {
    if (mask[s] == 0 || label[s] != 0) continue;
    next++;
    var sp = 0, area = 0, border = 0;
    stack[sp++] = s;
    label[s] = next;
    while (sp > 0) {
      final p = stack[--sp];
      area++;
      final x = p % dw, y = p ~/ dw;
      if (x == 0 || y == 0 || x == dw - 1 || y == dh - 1) border++;
      if (x > 0 && mask[p - 1] == 1 && label[p - 1] == 0) {
        label[p - 1] = next;
        stack[sp++] = p - 1;
      }
      if (x < dw - 1 && mask[p + 1] == 1 && label[p + 1] == 0) {
        label[p + 1] = next;
        stack[sp++] = p + 1;
      }
      if (y > 0 && mask[p - dw] == 1 && label[p - dw] == 0) {
        label[p - dw] = next;
        stack[sp++] = p - dw;
      }
      if (y < dh - 1 && mask[p + dw] == 1 && label[p + dw] == 0) {
        label[p + dw] = next;
        stack[sp++] = p + dw;
      }
    }
    // Kenarın çoğuna değen bileşen arka plandır; çok küçükler elenir.
    if (border > borderLen * 0.5) continue;
    if (area < total * 0.2) continue;
    if (area > bestArea) {
      bestArea = area;
      bestLabel = next;
    }
  }
  if (bestLabel == 0) return null;

  // 4) Delikleri doldur (yazı): kenardan başlayıp bileşen dışını boya.
  final outside = Uint8List(total);
  var sp = 0;
  void seed(int p) {
    if (label[p] != bestLabel && outside[p] == 0) {
      outside[p] = 1;
      stack[sp++] = p;
    }
  }

  for (var x = 0; x < dw; x++) {
    seed(x);
    seed((dh - 1) * dw + x);
  }
  for (var y = 0; y < dh; y++) {
    seed(y * dw);
    seed(y * dw + dw - 1);
  }
  while (sp > 0) {
    final p = stack[--sp];
    final x = p % dw, y = p ~/ dw;
    if (x > 0) seed(p - 1);
    if (x < dw - 1) seed(p + 1);
    if (y > 0) seed(p - dw);
    if (y < dh - 1) seed(p + dw);
  }
  var filledArea = 0;
  for (var i = 0; i < total; i++) {
    if (outside[i] == 0) filledArea++;
  }

  // 5) Köşeler: x+y ve x−y ekstremleri; en uç değerin 2 px yakınındaki
  // piksellerin ortalaması (tek piksel gürültüsüne karşı).
  final proj = [
    (int x, int y) => x + y, // sol-üst: min
    (int x, int y) => x - y, // sağ-üst: max
    (int x, int y) => x + y, // sağ-alt: max
    (int x, int y) => x - y, // sol-alt: min
  ];
  final sign = [-1, 1, 1, -1]; // min için işaret ters çevrilir
  final ext = List<int>.filled(4, -1 << 30);
  for (var i = 0; i < total; i++) {
    if (outside[i] == 1) continue;
    final x = i % dw, y = i ~/ dw;
    for (var k = 0; k < 4; k++) {
      final v = sign[k] * proj[k](x, y);
      if (v > ext[k]) ext[k] = v;
    }
  }
  final sx = List<double>.filled(4, 0), sy = List<double>.filled(4, 0);
  final cnt = List<int>.filled(4, 0);
  for (var i = 0; i < total; i++) {
    if (outside[i] == 1) continue;
    final x = i % dw, y = i ~/ dw;
    for (var k = 0; k < 4; k++) {
      if (sign[k] * proj[k](x, y) >= ext[k] - 2) {
        sx[k] += x;
        sy[k] += y;
        cnt[k]++;
      }
    }
  }
  ScanPoint pt(int k) =>
      (x: (sx[k] / cnt[k] + 0.5) / dw, y: (sy[k] / cnt[k] + 0.5) / dh);
  final quad = ScanQuad(pt(0), pt(1), pt(2), pt(3));

  // 6) Doğrulama.
  if (!quad.isConvex) return null;
  if (quad.area < 0.2) return null;
  // Bileşen dörtgeni yeterince dolduruyor mu? (gürültü kümelerini eler)
  if (filledArea < quad.area * total * 0.85) return null;
  final ang = quad.interiorAngles(aspect: dw / dh);
  if (ang.min < 45 || ang.max > 135) return null;
  return quad;
}

/// Ayrılabilir kutu bulanıklığı (Uint8, yarıçap r).
Uint8List _boxBlur(Uint8List s, int w, int h, int r) {
  final tmp = Uint8List(w * h), out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var sum = 0, n = 0;
      for (var k = math.max(0, x - r); k <= math.min(w - 1, x + r); k++) {
        sum += s[y * w + k];
        n++;
      }
      tmp[y * w + x] = sum ~/ n;
    }
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var sum = 0, n = 0;
      for (var k = math.max(0, y - r); k <= math.min(h - 1, y + r); k++) {
        sum += tmp[k * w + x];
        n++;
      }
      out[y * w + x] = sum ~/ n;
    }
  }
  return out;
}
