import 'dart:math' as math;
import 'dart:typed_data';

/// Ham piksel işlemleri (RGB 3 bayt/piksel veya gri 1 bayt/piksel).
/// Saf Dart, isolate içinde çalıştırılmak üzere tasarlandı.

/// Kutu ortalamasıyla küçültme ([channels] = 1 veya 3).
Uint8List boxResize(
    Uint8List src, int w, int h, int dw, int dh, int channels) {
  final out = Uint8List(dw * dh * channels);
  // Sütun aralıklarını bir kez hesapla.
  final xs0 = Int32List(dw), xs1 = Int32List(dw);
  for (var x = 0; x < dw; x++) {
    xs0[x] = (x * w) ~/ dw;
    xs1[x] = math.max(xs0[x] + 1, ((x + 1) * w) ~/ dw);
  }
  for (var y = 0; y < dh; y++) {
    final y0 = (y * h) ~/ dh;
    final y1 = math.max(y0 + 1, ((y + 1) * h) ~/ dh);
    for (var x = 0; x < dw; x++) {
      final x0 = xs0[x], x1 = xs1[x];
      final cnt = (x1 - x0) * (y1 - y0);
      for (var c = 0; c < channels; c++) {
        var sum = 0;
        for (var yy = y0; yy < y1; yy++) {
          var i = (yy * w + x0) * channels + c;
          for (var xx = x0; xx < x1; xx++) {
            sum += src[i];
            i += channels;
          }
        }
        out[(y * dw + x) * channels + c] = (sum + (cnt >> 1)) ~/ cnt;
      }
    }
  }
  return out;
}

/// RGB → gri (tamsayı luma).
Uint8List rgbToGray(Uint8List rgb, int pixels) {
  final g = Uint8List(pixels);
  for (var i = 0, j = 0; i < pixels; i++, j += 3) {
    g[i] = (rgb[j] * 77 + rgb[j + 1] * 150 + rgb[j + 2] * 29) >> 8;
  }
  return g;
}

/// Dörtgen kenar uzunluklarından hedef boyut (piksel uzayında), [maxSide] ile
/// sınırlı.
({int w, int h}) outputSize(List<({double x, double y})> q, int srcW, int srcH,
    int maxSide) {
  double d(({double x, double y}) a, ({double x, double y}) b) {
    final dx = (a.x - b.x) * srcW, dy = (a.y - b.y) * srcH;
    return math.sqrt(dx * dx + dy * dy);
  }

  var w = (d(q[0], q[1]) + d(q[3], q[2])) / 2;
  var h = (d(q[0], q[3]) + d(q[1], q[2])) / 2;
  w = math.max(w, 1);
  h = math.max(h, 1);
  final s = math.min(1.0, maxSide / math.max(w, h));
  return (w: math.max(1, (w * s).round()), h: math.max(1, (h * s).round()));
}

/// Perspektif düzeltme: birim kare → dörtgen homografisi (Heckbert) ile
/// bilinear örnekleme. [q] normalize köşeler (TL, TR, BR, BL).
Uint8List warpQuad(Uint8List src, int w, int h,
    List<({double x, double y})> q, int outW, int outH) {
  final x0 = q[0].x * w, y0 = q[0].y * h;
  final x1 = q[1].x * w, y1 = q[1].y * h;
  final x2 = q[2].x * w, y2 = q[2].y * h;
  final x3 = q[3].x * w, y3 = q[3].y * h;
  final dx1 = x1 - x2, dx2 = x3 - x2, dx3 = x0 - x1 + x2 - x3;
  final dy1 = y1 - y2, dy2 = y3 - y2, dy3 = y0 - y1 + y2 - y3;
  double g, hh;
  final det = dx1 * dy2 - dx2 * dy1;
  if ((dx3.abs() < 1e-9 && dy3.abs() < 1e-9) || det.abs() < 1e-12) {
    g = 0;
    hh = 0;
  } else {
    g = (dx3 * dy2 - dx2 * dy3) / det;
    hh = (dx1 * dy3 - dx3 * dy1) / det;
  }
  final a = x1 - x0 + g * x1, b = x3 - x0 + hh * x3, c = x0;
  final d = y1 - y0 + g * y1, e = y3 - y0 + hh * y3, f = y0;

  final out = Uint8List(outW * outH * 3);
  final maxX = w - 1, maxY = h - 1;
  var o = 0;
  for (var oy = 0; oy < outH; oy++) {
    final v = (oy + 0.5) / outH;
    for (var ox = 0; ox < outW; ox++) {
      final u = (ox + 0.5) / outW;
      final den = g * u + hh * v + 1;
      // Piksel merkezi kaydırması (-0.5) ile bilinear örnekleme.
      var sx = (a * u + b * v + c) / den - 0.5;
      var sy = (d * u + e * v + f) / den - 0.5;
      if (sx < 0) sx = 0;
      if (sy < 0) sy = 0;
      if (sx > maxX) sx = maxX.toDouble();
      if (sy > maxY) sy = maxY.toDouble();
      final ix = sx.toInt(), iy = sy.toInt();
      final fx = sx - ix, fy = sy - iy;
      final ix1 = ix < maxX ? ix + 1 : ix;
      final iy1 = iy < maxY ? iy + 1 : iy;
      final i00 = (iy * w + ix) * 3, i10 = (iy * w + ix1) * 3;
      final i01 = (iy1 * w + ix) * 3, i11 = (iy1 * w + ix1) * 3;
      final w00 = (1 - fx) * (1 - fy), w10 = fx * (1 - fy);
      final w01 = (1 - fx) * fy, w11 = fx * fy;
      out[o++] = (src[i00] * w00 +
              src[i10] * w10 +
              src[i01] * w01 +
              src[i11] * w11 +
              0.5)
          .toInt();
      out[o++] = (src[i00 + 1] * w00 +
              src[i10 + 1] * w10 +
              src[i01 + 1] * w01 +
              src[i11 + 1] * w11 +
              0.5)
          .toInt();
      out[o++] = (src[i00 + 2] * w00 +
              src[i10 + 2] * w10 +
              src[i01 + 2] * w01 +
              src[i11 + 2] * w11 +
              0.5)
          .toInt();
    }
  }
  return out;
}

/// Saat yönünde 90° katları ile döndürme (RGB).
({Uint8List rgb, int w, int h}) rotateQuarter(
    Uint8List src, int w, int h, int quarterTurns) {
  final t = ((quarterTurns % 4) + 4) % 4;
  if (t == 0) return (rgb: src, w: w, h: h);
  final nw = t == 2 ? w : h, nh = t == 2 ? h : w;
  final out = Uint8List(nw * nh * 3);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final int nx, ny;
      switch (t) {
        case 1:
          nx = h - 1 - y;
          ny = x;
        case 2:
          nx = w - 1 - x;
          ny = h - 1 - y;
        default:
          nx = y;
          ny = w - 1 - x;
      }
      final s = (y * w + x) * 3, d = (ny * nw + nx) * 3;
      out[d] = src[s];
      out[d + 1] = src[s + 1];
      out[d + 2] = src[s + 2];
    }
  }
  return (rgb: out, w: nw, h: nh);
}

// ---------------------------------------------------------------- Filtreler

/// Gri tonlama (RGB'de eşit kanallar; JPEG'de kroma ihmal edilebilir).
void applyGrayscale(Uint8List rgb, int pixels) {
  for (var i = 0, j = 0; i < pixels; i++, j += 3) {
    final g = (rgb[j] * 77 + rgb[j + 1] * 150 + rgb[j + 2] * 29) >> 8;
    rgb[j] = g;
    rgb[j + 1] = g;
    rgb[j + 2] = g;
  }
}

/// Ayrılabilir max filtresi (dilation), yarıçap [r].
Float32List _dilate(Float32List s, int w, int h, int r) {
  final tmp = Float32List(w * h), out = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var m = 0.0;
      for (var k = math.max(0, x - r); k <= math.min(w - 1, x + r); k++) {
        final v = s[y * w + k];
        if (v > m) m = v;
      }
      tmp[y * w + x] = m;
    }
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var m = 0.0;
      for (var k = math.max(0, y - r); k <= math.min(h - 1, y + r); k++) {
        final v = tmp[k * w + x];
        if (v > m) m = v;
      }
      out[y * w + x] = m;
    }
  }
  return out;
}

/// Ayrılabilir kutu bulanıklığı (kenarlarda mevcut piksellerin ortalaması).
Float32List _blur(Float32List s, int w, int h, int r) {
  final tmp = Float32List(w * h), out = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var sum = 0.0;
      var n = 0;
      for (var k = math.max(0, x - r); k <= math.min(w - 1, x + r); k++) {
        sum += s[y * w + k];
        n++;
      }
      tmp[y * w + x] = sum / n;
    }
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var sum = 0.0;
      var n = 0;
      for (var k = math.max(0, y - r); k <= math.min(h - 1, y + r); k++) {
        sum += tmp[k * w + x];
        n++;
      }
      out[y * w + x] = sum / n;
    }
  }
  return out;
}

/// Aydınlatma normalizasyonu: küçük kopyada arka planı kestir (dilation ile
/// yazıyı sil + bulanıklaştır), böl → kâğıt beyazlar, gölge kalkar; sonra
/// kontrast germe. Renkler korunur.
void applyEnhanced(Uint8List rgb, int w, int h) {
  final pixels = w * h;
  // 1) Küçük gri kopya (en uzun kenar ~160).
  final sc = math.min(1.0, 160 / math.max(w, h));
  final sw = math.max(2, (w * sc).round()), sh = math.max(2, (h * sc).round());
  final small = boxResize(rgb, w, h, sw, sh, 3);
  final lum = Float32List(sw * sh);
  for (var i = 0, j = 0; i < lum.length; i++, j += 3) {
    lum[i] = (small[j] * 77 + small[j + 1] * 150 + small[j + 2] * 29) / 256;
  }
  // 2) Arka plan: dilation (koyu yazıyı yok eder) + iki kez bulanıklaştırma.
  var bg = _dilate(lum, sw, sh, 3);
  bg = _blur(bg, sw, sh, 4);
  bg = _blur(bg, sw, sh, 4);

  // 3) Piksel başına bilinear arka plan örnekle ve böl.
  final cx0 = Int32List(w), cx1 = Int32List(w);
  final cfx = Float32List(w);
  for (var x = 0; x < w; x++) {
    var fx = (x + 0.5) * sw / w - 0.5;
    fx = fx.clamp(0.0, sw - 1.0);
    final i = fx.floor();
    cx0[x] = i;
    cx1[x] = math.min(i + 1, sw - 1);
    cfx[x] = fx - i;
  }
  for (var y = 0; y < h; y++) {
    var fy = (y + 0.5) * sh / h - 0.5;
    fy = fy.clamp(0.0, sh - 1.0);
    final iy = fy.floor(), iy1 = math.min(iy + 1, sh - 1);
    final wy = fy - iy;
    final r0 = iy * sw, r1 = iy1 * sw;
    var o = y * w * 3;
    for (var x = 0; x < w; x++) {
      final wx = cfx[x];
      final b = (bg[r0 + cx0[x]] * (1 - wx) + bg[r0 + cx1[x]] * wx) * (1 - wy) +
          (bg[r1 + cx0[x]] * (1 - wx) + bg[r1 + cx1[x]] * wx) * wy;
      // 0.94: kâğıt hafif doygunlaşıp saf beyaz olsun.
      final gain = 255 / (math.max(b, 24.0) * 0.94);
      for (var c = 0; c < 3; c++) {
        final v = rgb[o + c] * gain;
        rgb[o + c] = v >= 255 ? 255 : v.toInt();
      }
      o += 3;
    }
  }

  // 4) Kontrast germe: %1 siyah noktası (en çok 110) → 0.
  final hist = Int32List(256);
  for (var i = 0, j = 0; i < pixels; i++, j += 3) {
    hist[(rgb[j] * 77 + rgb[j + 1] * 150 + rgb[j + 2] * 29) >> 8]++;
  }
  var acc = 0, lo = 0;
  final target = pixels ~/ 100;
  while (lo < 110 && acc + hist[lo] < target) {
    acc += hist[lo];
    lo++;
  }
  if (lo > 0) {
    final lut = Uint8List(256);
    for (var v = 0; v < 256; v++) {
      lut[v] = ((v - lo) * 255 / (255 - lo)).clamp(0, 255).round();
    }
    for (var i = 0; i < pixels * 3; i++) {
      rgb[i] = lut[rgb[i]];
    }
  }
}

/// Uyarlamalı eşikleme (yerel ortalama, integral görüntü): piksel yerel
/// ortalamanın %87'sinden koyuysa siyah, değilse beyaz.
void applyBlackWhite(Uint8List rgb, int w, int h) {
  final gray = rgbToGray(rgb, w * h);
  final iw = w + 1;
  final integral = Int64List(iw * (h + 1));
  for (var y = 0; y < h; y++) {
    var row = 0;
    for (var x = 0; x < w; x++) {
      row += gray[y * w + x];
      integral[(y + 1) * iw + x + 1] = integral[y * iw + x + 1] + row;
    }
  }
  final r = math.max(7, math.min(w, h) ~/ 20);
  for (var y = 0; y < h; y++) {
    final ya = math.max(0, y - r), yb = math.min(h, y + r + 1);
    for (var x = 0; x < w; x++) {
      final xa = math.max(0, x - r), xb = math.min(w, x + r + 1);
      final sum = integral[yb * iw + xb] -
          integral[ya * iw + xb] -
          integral[yb * iw + xa] +
          integral[ya * iw + xa];
      final mean = sum / ((xb - xa) * (yb - ya));
      final v = gray[y * w + x] < mean * 0.87 ? 0 : 255;
      final o = (y * w + x) * 3;
      rgb[o] = v;
      rgb[o + 1] = v;
      rgb[o + 2] = v;
    }
  }
}
