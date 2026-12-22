import 'dart:math' as math;
import 'dart:typed_data';

/// PaddleOCR (PP-OCRv5) ön / son işlemleri — saf Dart, model çalıştırıcıdan bağımsız.
///
/// Ayarlar resmî model dosyalarından (docs/ocr_models/*.yml) alınmıştır:
/// - algılama: ImageNet ortalama/sapma ile normalize, BGR, kenarlar 32'nin katı;
///   DB son işlemi: eşik 0.3, kutu puanı 0.6, genişletme oranı 1.5
/// - tanıma: yükseklik 48, (x/255 − 0.5) / 0.5, BGR, CTC (0 = boş, sonda boşluk karakteri)
///
/// Bu fonksiyonlar ağırdır; arka plan isolate'inde (Isolate.run) çağrılmalıdır.

/// Bir noktanın kaynak resimdeki konumu (piksel).
typedef OcrPoint = ({double x, double y});

/// Algılanan bir metin satırının dörtgeni (sol-üst, sağ-üst, sağ-alt, sol-alt; piksel).
class OcrBox {
  const OcrBox(this.points, this.score);

  final List<OcrPoint> points;
  final double score;

  double get top => points.map((p) => p.y).reduce(math.min);
  double get left => points.map((p) => p.x).reduce(math.min);
}

/// Tanınan bir satır.
class OcrLine {
  const OcrLine({required this.text, required this.confidence, required this.box});

  final String text;

  /// 0..1 (karakter olasılıklarının ortalaması).
  final double confidence;

  /// Kaynak resimdeki dörtgen (sol-üst, sağ-üst, sağ-alt, sol-alt; piksel).
  final List<OcrPoint> box;
}

// ============================================================ Algılama girişi

/// Algılama modeline giriş: NCHW float (1×3×H×W) ve kaynak → giriş ölçeği.
class DetInput {
  const DetInput(this.data, this.width, this.height, this.scaleX, this.scaleY);

  final Float32List data;
  final int width;
  final int height;

  /// Giriş pikseli = kaynak pikseli × ölçek.
  final double scaleX;
  final double scaleY;
}

const _detMean = [0.485, 0.456, 0.406];
const _detStd = [0.229, 0.224, 0.225];

/// [rgba] (genişlik × yükseklik × 4) resmini algılama girişine çevirir: uzun kenar
/// [longSide] olacak şekilde ölçeklenir, kenarlar 32'nin katına yuvarlanır.
DetInput prepareDetInput(Uint8List rgba, int width, int height, {int longSide = 960}) {
  final ratio = longSide / math.max(width, height);
  int round32(double v) => math.max(32, (v / 32).round() * 32);
  final dw = round32(width * ratio);
  final dh = round32(height * ratio);
  final sx = dw / width;
  final sy = dh / height;
  final plane = dw * dh;
  final out = Float32List(3 * plane);
  for (var y = 0; y < dh; y++) {
    final fy = (y + 0.5) / sy - 0.5;
    for (var x = 0; x < dw; x++) {
      final fx = (x + 0.5) / sx - 0.5;
      final i = y * dw + x;
      // BGR sırası (model öyle eğitildi), ImageNet normalizasyonu
      for (var c = 0; c < 3; c++) {
        final v = _bilinear(rgba, width, height, fx, fy, 2 - c) / 255.0;
        out[c * plane + i] = (v - _detMean[c]) / _detStd[c];
      }
    }
  }
  return DetInput(out, dw, dh, sx, sy);
}

/// RGBA resimde ([channel]: 0=R 1=G 2=B) çift doğrusal örnekleme.
double _bilinear(Uint8List rgba, int w, int h, double fx, double fy, int channel) {
  final x0 = fx.floor().clamp(0, w - 1);
  final y0 = fy.floor().clamp(0, h - 1);
  final x1 = math.min(x0 + 1, w - 1);
  final y1 = math.min(y0 + 1, h - 1);
  final ax = (fx - x0).clamp(0.0, 1.0);
  final ay = (fy - y0).clamp(0.0, 1.0);
  final p00 = rgba[(y0 * w + x0) * 4 + channel];
  final p10 = rgba[(y0 * w + x1) * 4 + channel];
  final p01 = rgba[(y1 * w + x0) * 4 + channel];
  final p11 = rgba[(y1 * w + x1) * 4 + channel];
  final top = p00 + (p10 - p00) * ax;
  final bottom = p01 + (p11 - p01) * ax;
  return top + (bottom - top) * ay;
}

// ============================================================ DB son işlemi

/// Olasılık haritasından ([prob], [mapW]×[mapH]) metin dörtgenlerini çıkarır ve kaynak
/// resim koordinatlarına ([scaleX], [scaleY] ile) geri ölçekler.
List<OcrBox> detectBoxes(
  Float32List prob,
  int mapW,
  int mapH, {
  required double scaleX,
  required double scaleY,
  double threshold = 0.3,
  double boxThreshold = 0.6,
  double unclipRatio = 1.5,
  int maxCandidates = 1000,
  int minSize = 3,
}) {
  final visited = Uint8List(mapW * mapH);
  final boxes = <OcrBox>[];
  final stack = <int>[];
  for (var start = 0; start < prob.length && boxes.length < maxCandidates; start++) {
    if (visited[start] != 0 || prob[start] <= threshold) continue;
    // 8 komşulu bağlı bileşen; her satırın en sol / en sağ pikseli dış hat için tutulur.
    final rowMin = <int, int>{};
    final rowMax = <int, int>{};
    var sum = 0.0;
    var count = 0;
    stack
      ..clear()
      ..add(start);
    visited[start] = 1;
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      final x = i % mapW;
      final y = i ~/ mapW;
      sum += prob[i];
      count++;
      final lo = rowMin[y];
      if (lo == null || x < lo) rowMin[y] = x;
      final hi = rowMax[y];
      if (hi == null || x > hi) rowMax[y] = x;
      for (var dy = -1; dy <= 1; dy++) {
        final ny = y + dy;
        if (ny < 0 || ny >= mapH) continue;
        for (var dx = -1; dx <= 1; dx++) {
          final nx = x + dx;
          if (nx < 0 || nx >= mapW || (dx == 0 && dy == 0)) continue;
          final j = ny * mapW + nx;
          if (visited[j] == 0 && prob[j] > threshold) {
            visited[j] = 1;
            stack.add(j);
          }
        }
      }
    }
    if (count < 4) continue;
    final score = sum / count;
    if (score < boxThreshold) continue;
    final pts = <OcrPoint>[];
    rowMin.forEach((y, x) => pts.add((x: x.toDouble(), y: y.toDouble())));
    rowMax.forEach((y, x) => pts.add((x: x + 1.0, y: y.toDouble())));
    // Piksel merkezleri yerine kenarlar: alt satırın altını da kapsa.
    rowMin.forEach((y, x) => pts.add((x: x.toDouble(), y: y + 1.0)));
    rowMax.forEach((y, x) => pts.add((x: x + 1.0, y: y + 1.0)));
    final rect = minAreaRect(convexHull(pts));
    if (math.min(rect.width, rect.height) < minSize) continue;
    // Genişletme (unclip): d = alan × oran / çevre; dikdörtgen her yönde d kadar büyür.
    final d = rect.width * rect.height * unclipRatio / (2 * (rect.width + rect.height));
    final grown = RotatedRect(rect.cx, rect.cy, rect.width + 2 * d, rect.height + 2 * d, rect.angle);
    if (math.min(grown.width, grown.height) < minSize + 2) continue;
    final corners = grown.orderedCorners();
    boxes.add(
      OcrBox([
        for (final c in corners)
          (x: (c.x / scaleX).clamp(0.0, mapW / scaleX), y: (c.y / scaleY).clamp(0.0, mapH / scaleY)),
      ], score),
    );
  }
  return sortBoxes(boxes);
}

/// Okuma sırası: yukarıdan aşağı, aynı satırdakiler soldan sağa.
///
/// Kutular önce satırlara toplanır (sayfanın ortanca eğimi düzeltilerek), sonra sıralanır:
/// hafif eğik taramada da tablo sütunları karışmaz.
List<OcrBox> sortBoxes(List<OcrBox> boxes) {
  if (boxes.length < 2) return [...boxes];
  final angles = [
    for (final b in boxes)
      if (_side(b.points[0], b.points[1]) >= _side(b.points[0], b.points[3]))
        math.atan2(b.points[1].y - b.points[0].y, b.points[1].x - b.points[0].x),
  ]..sort();
  final angle = angles.isEmpty ? 0.0 : angles[angles.length ~/ 2];
  final c = math.cos(angle);
  final s = math.sin(angle);
  final items = [
    for (final b in boxes)
      () {
        final x = (b.points[0].x + b.points[2].x) / 2;
        final y = (b.points[0].y + b.points[2].y) / 2;
        return (box: b, x: x * c + y * s, y: y * c - x * s, h: _side(b.points[0], b.points[3]));
      }(),
  ]..sort((a, b) => a.y.compareTo(b.y));
  final out = <OcrBox>[];
  var row = [items.first];
  void flush() {
    row.sort((a, b) => a.x.compareTo(b.x));
    out.addAll(row.map((e) => e.box));
  }

  for (final item in items.skip(1)) {
    final y = row.fold(0.0, (sum, e) => sum + e.y) / row.length;
    final h = row.map((e) => e.h).reduce(math.min);
    if ((item.y - y).abs() < 0.5 * math.min(h, item.h)) {
      row.add(item);
    } else {
      flush();
      row = [item];
    }
  }
  flush();
  return out;
}

double _side(OcrPoint a, OcrPoint b) => math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));

/// Dönmüş dikdörtgen (merkez, boyut, açı radyan).
class RotatedRect {
  const RotatedRect(this.cx, this.cy, this.width, this.height, this.angle);

  final double cx;
  final double cy;
  final double width;
  final double height;
  final double angle;

  /// Köşeler: sol-üst, sağ-üst, sağ-alt, sol-alt (ekran koordinatı, y aşağı).
  List<OcrPoint> orderedCorners() {
    final c = math.cos(angle);
    final s = math.sin(angle);
    final hw = width / 2;
    final hh = height / 2;
    final raw = <OcrPoint>[
      for (final (u, v) in [(-hw, -hh), (hw, -hh), (hw, hh), (-hw, hh)]) (x: cx + u * c - v * s, y: cy + u * s + v * c),
    ];
    return orderQuad(raw);
  }
}

/// Dört noktayı sol-üst, sağ-üst, sağ-alt, sol-alt sırasına koyar (PaddleOCR ile aynı kural).
List<OcrPoint> orderQuad(List<OcrPoint> pts) {
  final byX = [...pts]..sort((a, b) => a.x.compareTo(b.x));
  final left = [byX[0], byX[1]]..sort((a, b) => a.y.compareTo(b.y));
  final right = [byX[2], byX[3]]..sort((a, b) => a.y.compareTo(b.y));
  return [left[0], right[0], right[1], left[1]];
}

/// Dışbükey zarf (Andrew'un monoton zinciri).
List<OcrPoint> convexHull(List<OcrPoint> points) {
  final pts = {for (final p in points) '${p.x},${p.y}': p}.values.toList()
    ..sort((a, b) => a.x != b.x ? a.x.compareTo(b.x) : a.y.compareTo(b.y));
  if (pts.length < 3) return pts;
  double cross(OcrPoint o, OcrPoint a, OcrPoint b) => (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);
  final lower = <OcrPoint>[];
  for (final p in pts) {
    while (lower.length >= 2 && cross(lower[lower.length - 2], lower.last, p) <= 0) {
      lower.removeLast();
    }
    lower.add(p);
  }
  final upper = <OcrPoint>[];
  for (final p in pts.reversed) {
    while (upper.length >= 2 && cross(upper[upper.length - 2], upper.last, p) <= 0) {
      upper.removeLast();
    }
    upper.add(p);
  }
  return [...lower.sublist(0, lower.length - 1), ...upper.sublist(0, upper.length - 1)];
}

/// En küçük alanlı çevreleyen dikdörtgen (dönen kumpas; her zarf kenarı bir eksen adayı).
RotatedRect minAreaRect(List<OcrPoint> hull) {
  if (hull.isEmpty) return const RotatedRect(0, 0, 0, 0, 0);
  if (hull.length < 3) {
    final xs = hull.map((p) => p.x);
    final ys = hull.map((p) => p.y);
    final x0 = xs.reduce(math.min), x1 = xs.reduce(math.max);
    final y0 = ys.reduce(math.min), y1 = ys.reduce(math.max);
    return RotatedRect((x0 + x1) / 2, (y0 + y1) / 2, x1 - x0, y1 - y0, 0);
  }
  RotatedRect? best;
  var bestArea = double.infinity;
  for (var i = 0; i < hull.length; i++) {
    final a = hull[i];
    final b = hull[(i + 1) % hull.length];
    final angle = math.atan2(b.y - a.y, b.x - a.x);
    final c = math.cos(angle);
    final s = math.sin(angle);
    var minU = double.infinity, maxU = -double.infinity, minV = double.infinity, maxV = -double.infinity;
    for (final p in hull) {
      final u = p.x * c + p.y * s;
      final v = -p.x * s + p.y * c;
      minU = math.min(minU, u);
      maxU = math.max(maxU, u);
      minV = math.min(minV, v);
      maxV = math.max(maxV, v);
    }
    final area = (maxU - minU) * (maxV - minV);
    if (area < bestArea) {
      bestArea = area;
      final cu = (minU + maxU) / 2;
      final cv = (minV + maxV) / 2;
      best = RotatedRect(cu * c - cv * s, cu * s + cv * c, maxU - minU, maxV - minV, angle);
    }
  }
  // Açıyı [-45°, 45°] aralığına getir (genişlik metnin ilerleme yönü olsun).
  var r = best!;
  var angle = r.angle;
  var w = r.width;
  var h = r.height;
  while (angle > math.pi / 4) {
    angle -= math.pi / 2;
    final t = w;
    w = h;
    h = t;
  }
  while (angle < -math.pi / 4) {
    angle += math.pi / 2;
    final t = w;
    w = h;
    h = t;
  }
  return RotatedRect(r.cx, r.cy, w, h, angle);
}

// ============================================================ Tanıma girişi

const kRecHeight = 48;

/// Bir satırın düzeltilmiş (döndürülmemiş) kırpması: RGBA, genişlik × yükseklik.
class LineCrop {
  const LineCrop(this.rgba, this.width, this.height);

  final Uint8List rgba;
  final int width;
  final int height;

  double get ratio => width / height;
}

/// Tanınacak bir kırpma: hangi kutudan ([box]) alındığı ve metnin okuma yönüne göre
/// köşeleri ([quad]: başlangıç-üst, bitiş-üst, bitiş-alt, başlangıç-alt).
class OrientedCrop {
  const OrientedCrop(this.box, this.crop, this.quad);

  final int box;
  final LineCrop crop;
  final List<OcrPoint> quad;
}

/// Dörtgenin denenecek kırpmaları. Yatay satırda tek kırpma; dikey satırda (yükseklik ≥ 1.5 ×
/// genişlik) yukarıdan aşağı ve aşağıdan yukarı okunuşlar, kısa kutularda ("1", "I" gibi tek
/// harfler) dik hâli de. En güvenli sonuç seçilir; [OrientedCrop.quad] onun yönünü taşır.
List<OrientedCrop> orientedCrops(Uint8List rgba, int width, int height, int box, List<OcrPoint> quad) {
  final crop = cropQuad(rgba, width, height, quad);
  final [tl, tr, br, bl] = quad;
  if (crop.height < crop.width * 1.5) return [OrientedCrop(box, crop, quad)];
  final down = rotateCrop90(crop);
  return [
    OrientedCrop(box, down, [tr, br, bl, tl]),
    OrientedCrop(box, rotateCrop90(rotateCrop90(down)), [bl, tl, tr, br]),
    if (crop.height < crop.width * 3) OrientedCrop(box, crop, quad),
  ];
}

/// Dörtgeni (sol-üst, sağ-üst, sağ-alt, sol-alt) eksene hizalı bir kırpmaya çevirir
/// (afin dönüşüm + çift doğrusal örnekleme).
LineCrop cropQuad(Uint8List rgba, int width, int height, List<OcrPoint> quad) {
  final cw = math.max(1, math.max(_side(quad[0], quad[1]), _side(quad[3], quad[2])).round());
  final ch = math.max(1, math.max(_side(quad[0], quad[3]), _side(quad[1], quad[2])).round());
  final out = Uint8List(cw * ch * 4);
  final o = quad[0];
  final ux = ((quad[1].x - quad[0].x) / cw, (quad[1].y - quad[0].y) / cw);
  final vy = ((quad[3].x - quad[0].x) / ch, (quad[3].y - quad[0].y) / ch);
  for (var y = 0; y < ch; y++) {
    for (var x = 0; x < cw; x++) {
      final fx = o.x + (x + 0.5) * ux.$1 + (y + 0.5) * vy.$1 - 0.5;
      final fy = o.y + (x + 0.5) * ux.$2 + (y + 0.5) * vy.$2 - 0.5;
      final i = (y * cw + x) * 4;
      for (var c = 0; c < 3; c++) {
        out[i + c] = _bilinear(rgba, width, height, fx, fy, c).round().clamp(0, 255);
      }
      out[i + 3] = 255;
    }
  }
  return LineCrop(out, cw, ch);
}

/// Kırpmayı saat yönünün tersine 90° döndürür (dikey metin yatay okunur).
LineCrop rotateCrop90(LineCrop c) {
  final out = Uint8List(c.rgba.length);
  for (var y = 0; y < c.height; y++) {
    for (var x = 0; x < c.width; x++) {
      final src = (y * c.width + x) * 4;
      final nx = y;
      final ny = c.width - 1 - x;
      final dst = (ny * c.height + nx) * 4;
      out.setRange(dst, dst + 4, c.rgba, src);
    }
  }
  return LineCrop(out, c.height, c.width);
}

/// Tanıma toplu girişi: N×3×48×W float ve her kırpmanın gerçek genişliği.
class RecBatch {
  const RecBatch(this.data, this.count, this.width);

  final Float32List data;
  final int count;
  final int width;
}

/// Kırpmaları 48 piksel yüksekliğe ölçekler, aynı genişliğe (en geniş, en az 320) sıfırla
/// doldurur ve normalize eder: (x/255 − 0.5) / 0.5, BGR.
RecBatch prepareRecBatch(List<LineCrop> crops, {int maxWidth = 3200}) {
  var maxRatio = 320 / kRecHeight;
  for (final c in crops) {
    maxRatio = math.max(maxRatio, c.width / c.height);
  }
  final width = math.min(maxWidth, (kRecHeight * maxRatio).ceil());
  final plane = kRecHeight * width;
  final out = Float32List(crops.length * 3 * plane);
  for (var n = 0; n < crops.length; n++) {
    final c = crops[n];
    final rw = math.min(width, math.max(1, (kRecHeight * c.width / c.height).ceil()));
    final sx = rw / c.width;
    final sy = kRecHeight / c.height;
    final base = n * 3 * plane;
    for (var y = 0; y < kRecHeight; y++) {
      final fy = (y + 0.5) / sy - 0.5;
      for (var x = 0; x < rw; x++) {
        final fx = (x + 0.5) / sx - 0.5;
        for (var ch = 0; ch < 3; ch++) {
          final v = _bilinear(c.rgba, c.width, c.height, fx, fy, 2 - ch) / 255.0;
          out[base + ch * plane + y * width + x] = (v - 0.5) / 0.5;
        }
      }
    }
  }
  return RecBatch(out, crops.length, width);
}

/// Kırpmaları (en-boy oranına göre sıralı gelir) toplu tanıma gruplarına böler: çıktı
/// (N × T × C float) [maxBytes]'ı aşmasın. Çok dilli modelde C ≈ 18 700 olduğundan
/// uzun satırlar tek tek, kısa satırlar birlikte gider. Gruplar [crops] sıralarıdır.
List<List<int>> planRecBatches(List<LineCrop> crops, {required int classes, int maxBytes = 32 << 20, int maxCount = 8}) {
  final batches = <List<int>>[];
  var current = <int>[];
  var maxRatio = 320 / kRecHeight;
  for (var i = 0; i < crops.length; i++) {
    final ratio = math.max(maxRatio, crops[i].width / crops[i].height);
    final steps = (kRecHeight * ratio / 8).ceil(); // CTC zaman adımı ≈ genişlik / 8
    final bytes = (current.length + 1) * steps * classes * 4;
    if (current.isNotEmpty && (bytes > maxBytes || current.length >= maxCount)) {
      batches.add(current);
      current = [];
      maxRatio = math.max(320 / kRecHeight, crops[i].width / crops[i].height);
    } else {
      maxRatio = ratio;
    }
    current.add(i);
  }
  if (current.isNotEmpty) batches.add(current);
  return batches;
}

final _turkishOnly = RegExp('[ğĞşŞıİ]');
final _letter = RegExp(r'\p{L}', unicode: true);
final _word = RegExp(r'\p{L}+', unicode: true);

/// Metinler Türkçe mi? Türkçeye özgü harfler (ğ, ş, ı, İ) harflerin en az %2'si olmalı
/// (Türkçe metinde ~%8); İspanyolca bir sayfada tek bir "ı" yanlış okuması yetmesin.
/// Sayfa düzeyinde bakılır: tek satırlık "DÍLEKÇE" başlığı da Türkçe sayfada düzeltilsin.
bool looksTurkish(Iterable<String> texts) {
  var letters = 0;
  var turkish = 0;
  for (final text in texts) {
    letters += _letter.allMatches(text).length;
    turkish += _turkishOnly.allMatches(text).length;
  }
  return turkish > 0 && turkish * 50 >= letters;
}

/// Modelin İ / I harfinde yaptığı tipik hataları düzeltir.
/// * Büyük harfli kelimede küçük i türevleri: "GiRİŞ" → "GİRİŞ", "iZMiR" → "İZMİR".
/// * Türkçe metinde aksanlı İ: "GÍRÍŞ" → "GİRİŞ" (İspanyolca gibi dillerde "í" korunur).
///
/// [turkish] verilmezse yalnızca bu satıra bakılır.
String normalizeTurkishOcr(String text, {bool? turkish}) {
  final tr = turkish ?? looksTurkish([text]);
  final words = [for (final m in _word.allMatches(text)) m[0]!];
  // Satırda başka büyük harfli kelime varsa iki harfli kanıt da yeter ("BiR ADET").
  bool capsNeighbour(String word) => words.any((w) => w != word && w.length > 1 && _capsEvidence(w) >= 2 && w == w.toUpperCase());
  final fixed = text.replaceAllMapped(_word, (m) {
    final word = m[0]!;
    if (_mixedCaseTerms.contains(word)) return word;
    // Formül / birim: "SiO2"
    final next = m.end < text.length ? text.codeUnitAt(m.end) : 0;
    if (next >= 0x30 && next <= 0x39 && _capsEvidence(word) < 3) return word;
    final strong = _capsEvidence(word) >= 3 || word.contains(_strongCaps) || capsNeighbour(word);
    return strong ? _fixCapsWord(word, tr) : word;
  });
  if (!tr) return fixed;
  return fixed.replaceAll('Í', 'İ').replaceAll('Ì', 'İ').replaceAll('í', 'i').replaceAll('ì', 'i');
}

/// Küçük i'yi bilerek içeren yaygın yazımlar.
const _mixedCaseTerms = {
  'iOS', 'iPSC', 'iSCSI', 'WiFi', 'HiFi', 'SciFi', 'WiMAX', 'LiDAR', 'KiB', 'MiB', 'GiB', 'TiB', 'PiB', //
  'NiMH', 'LiOH', 'SiC', 'SiO', 'TiO', 'NiO', 'TiN', 'SiN',
};

/// Küçük i'nin yanlış okuma olduğunu tek başına gösteren harfler: aksanlı / noktasız türevler
/// ya da ASCII dışı büyük harf ("GiRİŞ").
final _strongCaps = RegExp(r'[íìıÇĞİÖŞÜ]');

/// Kelimedeki büyük harf sayısı; i türevleri dışında küçük harf varsa 0 (karışık yazım).
int _capsEvidence(String word) {
  var upper = 0;
  for (final ch in word.split('')) {
    if ('iíìı'.contains(ch)) continue;
    if (ch == ch.toLowerCase() || ch != ch.toUpperCase()) return 0;
    upper++;
  }
  return upper;
}

/// Tamamı büyük harf olan (en az iki büyük harfli) bir kelimenin içindeki küçük i / ı
/// harflerini büyütür. Türkçede noktalı küçük i → İ, noktasız ı → I.
String _fixCapsWord(String word, bool turkish) {
  if (_capsEvidence(word) < 2) return word;
  final out = StringBuffer();
  for (final ch in word.split('')) {
    out.write(switch (ch) {
      'ı' => 'I',
      'i' || 'í' || 'ì' when turkish => 'İ',
      'i' => 'I',
      'í' => 'Í',
      'ì' => 'Ì',
      _ => ch,
    });
  }
  return out.toString();
}

// ============================================================ CTC çözme

/// Tanıma çıktısını ([probs]: N×T×C) metne çevirir. Sınıf 0 = boş; i ≥ 1 → [dict][i−1];
/// sözlüğün bir sonrası boşluk karakteridir. Ardışık tekrarlar birleştirilir.
List<({String text, double confidence})> ctcDecode(Float32List probs, int n, int t, int classes, List<String> dict) {
  final results = <({String text, double confidence})>[];
  for (var b = 0; b < n; b++) {
    final buf = StringBuffer();
    var last = -1;
    var sum = 0.0;
    var count = 0;
    for (var step = 0; step < t; step++) {
      final base = (b * t + step) * classes;
      var best = 0;
      var bestP = probs[base];
      for (var k = 1; k < classes; k++) {
        final p = probs[base + k];
        if (p > bestP) {
          bestP = p;
          best = k;
        }
      }
      if (best != 0 && best != last) {
        final index = best - 1;
        buf.write(index < dict.length ? dict[index] : ' ');
        sum += bestP;
        count++;
      }
      last = best;
    }
    results.add((text: buf.toString().trim(), confidence: count == 0 ? 0 : sum / count));
  }
  return results;
}
