import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'pdf_document.dart';
import 'pdf_filters.dart';
import 'pdf_objects.dart';

/// Resim sıkıştırma seviyesinin ayarları.
class ImageLevelSettings {
  const ImageLevelSettings({required this.maxSide, required this.quality, required this.flateToJpeg});

  /// Uzun kenarın en büyük piksel değeri.
  final int maxSide;

  /// JPEG kalitesi (1–100).
  final int quality;

  /// Flate/ham fotoğraflar JPEG'e çevrilebilir mi?
  final bool flateToJpeg;
}

enum _Source { raw, flate, dct }

/// Uygun resim XObject'lerini küçültüp yeniden sıkıştırır (her seferinde tek resim).
class PdfImageRecompressor {
  PdfImageRecompressor(this.doc, this.settings);

  final PdfInputDocument doc;
  final ImageLevelSettings settings;

  /// Kod çözmede izin verilen en büyük piksel sayısı (bellek sınırı).
  static const int maxPixels = 50 * 1000 * 1000;

  /// Bu boyuttan büyük kodlanmış akışlar belleğe alınmaz.
  static const int _maxEncodedBytes = 256 * 1024 * 1024;

  /// Ucuz sözlük denetimi: aday olabilir mi?
  bool isCandidate(PdfStream stream) => _plan(stream) != null;

  /// Resmi işler. Kazanç %10'dan azsa ya da desteklenmiyorsa dokunmaz ve `false` döner.
  ///
  /// [isMask]: başka bir resmin /SMask'ı (JPEG'e çevrilmez, yalnızca küçültülür).
  bool process(PdfStream stream, {bool isMask = false}) {
    final plan = _plan(stream);
    if (plan == null) return false;
    try {
      return _process(stream, plan, isMask);
    } catch (_) {
      // Çözülemeyen / bozuk resim olduğu gibi (bayt bayt) kalır.
      stream.data = null;
      return false;
    }
  }

  bool _process(PdfStream stream, _Plan plan, bool isMask) {
    final w = plan.width;
    final h = plan.height;
    final longest = math.max(w, h);
    var tw = w;
    var th = h;
    if (longest > settings.maxSide) {
      final f = settings.maxSide / longest;
      tw = math.max(1, (w * f).round());
      th = math.max(1, (h * f).round());
    }
    final downscale = tw != w || th != h;
    // JPEG'e yalnızca düz RGB / düz gri resim çevrilebilir: maske (/SMask) JPEG olursa RGB
    // olur ve geçersizleşir; kalibre gri (ICCBased N=1, CalGray) DeviceRGB'ye düşerse tonları kayar.
    final mayJpeg = !isMask && (plan.components == 3 || plan.plainGray);
    if (!mayJpeg && !downscale) return false;
    // Yüksek seviyede Flate/ham resim JPEG olmaz: yalnızca büyükse küçültülür.
    if (plan.source != _Source.dct && !downscale && !settings.flateToJpeg) return false;

    final encoded = doc.readRaw(stream);
    img.Image? image;
    switch (plan.source) {
      case _Source.dct:
        final info = _jpegInfo(encoded);
        if (info == null || info.components != plan.components || info.width != w || info.height != h) return false;
        // Ölçekli çözme (1/2, 1/4, 1/8) büyük küçültmelerde hızlı ve az bellekli.
        var scale = 1;
        final ratio = longest / math.max(1, math.max(tw, th));
        for (final s in const [8, 4, 2]) {
          if (ratio >= s) {
            scale = s;
            break;
          }
        }
        // EXIF yönü PDF'te yok sayılır; çözücü uygulamasın diye EXIF atılır.
        image = img.decodeJpg(_stripExif(encoded), maxPixels: maxPixels, scale: scale);
      case _Source.flate:
        // Beklenen boyut belli: fazlası açılmaz (zip bombasına karşı).
        final rowBytes = w * plan.components + (plan.predictor >= 10 ? 1 : 0);
        var pixels = inflateBytesLimited(encoded, maxOutput: rowBytes * h + 4096);
        if (plan.predictor >= 10) {
          pixels = undoPredictor(pixels, predictor: plan.predictor, colors: plan.components, columns: w);
        }
        image = _fromPixels(pixels, w, h, plan.components);
      case _Source.raw:
        image = _fromPixels(encoded, w, h, plan.components);
    }
    if (image == null) return false;
    image
      ..exif = img.ExifData()
      ..iccProfile = null;

    if (image.width != tw || image.height != th) {
      final big = image.width / tw >= 2 || image.height / th >= 2;
      image = img.copyResize(
        image,
        width: tw,
        height: th,
        interpolation: big ? img.Interpolation.average : img.Interpolation.linear,
      );
    }

    final toJpeg = mayJpeg && (plan.source == _Source.dct || (settings.flateToJpeg && _looksLikePhoto(image, plan.components)));
    Uint8List out;
    if (toJpeg) {
      // JpegEncoder her zaman 3 bileşen yazar: gri resim RGB'ye çevrilir.
      final rgb = image.numChannels == 3 ? image : image.convert(numChannels: 3);
      out = img.JpegEncoder(quality: settings.quality).encode(rgb, chroma: img.JpegChroma.yuv420);
    } else {
      if (!downscale) return false;
      final channels = image.numChannels == plan.components ? image : image.convert(numChannels: plan.components);
      out = deflateBytes(channels.getBytes());
    }
    if (out.length >= stream.length * 0.9) return false;

    final dict = stream.dict;
    stream.data = out;
    dict['Width'] = tw;
    dict['Height'] = th;
    dict['BitsPerComponent'] = 8;
    dict['Filter'] = PdfName(toJpeg ? 'DCTDecode' : 'FlateDecode');
    dict.remove('DecodeParms');
    if (toJpeg && plan.components == 1) dict['ColorSpace'] = const PdfName('DeviceRGB');
    dict['Length'] = out.length;
    return true;
  }

  /// Uygunluk denetimi (yalnızca sözlük; veri okunmaz).
  _Plan? _plan(PdfStream stream) {
    if (stream.length > _maxEncodedBytes || stream.data != null) return null;
    final d = stream.dict;
    final r = doc.resolve;
    if (d.containsKey('F')) return null; // dış dosya
    final subtype = r(d['Subtype']);
    if (subtype is! PdfName || subtype.value != 'Image') return null;
    if (asInt(r(d['BitsPerComponent'])) != 8) return null;
    if (r(d['ImageMask']) == true) return null;
    if (d.containsKey('Decode') || d.containsKey('Matte')) return null;
    if (r(d['Mask']) is List) return null; // renk anahtarı maskesi
    // /Matte'li (önceden karıştırılmış) maskenin boyutu ana resimle aynı olmalı: dokunulmaz.
    final smask = r(d['SMask']);
    if (smask is PdfStream && smask.dict.containsKey('Matte')) return null;
    final w = asInt(r(d['Width'])) ?? 0;
    final h = asInt(r(d['Height'])) ?? 0;
    if (w <= 0 || h <= 0 || (w < 64 && h < 64) || w * h > maxPixels) return null;
    final components = _components(d['ColorSpace']);
    if (components == null) return null;
    final plainGray = components == 1 && _isPlainGray(d['ColorSpace']);

    final filters = filterNames(r(d['Filter']));
    if (filters.length > 1) return null;
    var parms = r(d['DecodeParms']);
    if (parms is List) {
      if (parms.length > 1) return null;
      parms = parms.isEmpty ? null : r(parms.first);
    }
    final parmsDict = parms is PdfDict ? parms : null;

    if (filters.isEmpty) return _Plan(_Source.raw, w, h, components, 1, plainGray);
    switch (filters.single) {
      case 'DCTDecode' || 'DCT':
        if (parmsDict != null && parmsDict.containsKey('ColorTransform')) return null;
        return _Plan(_Source.dct, w, h, components, 1, plainGray);
      case 'FlateDecode' || 'Fl':
        final predictor = asInt(r(parmsDict?['Predictor'])) ?? 1;
        if (predictor == 1) return _Plan(_Source.flate, w, h, components, 1, plainGray);
        if (predictor < 10 || predictor > 15) return null;
        final colors = asInt(r(parmsDict?['Colors'])) ?? 1;
        final bpc = asInt(r(parmsDict?['BitsPerComponent'])) ?? 8;
        final columns = asInt(r(parmsDict?['Columns'])) ?? 1;
        if (colors != components || bpc != 8 || columns != w) return null;
        return _Plan(_Source.flate, w, h, components, predictor, plainGray);
      default:
        return null; // JPX, JBIG2, CCITT, LZW, RunLength...
    }
  }

  /// Kalibrasyonsuz gri mi? (DeviceGray; JPEG'e çevrilirken DeviceRGB'ye geçmek renk kaydırmaz.)
  bool _isPlainGray(Object? value) {
    final cs = doc.resolve(value);
    if (cs is PdfName) return cs.value == 'DeviceGray' || cs.value == 'G';
    if (cs is List && cs.length == 1) {
      final family = doc.resolve(cs.first);
      return family is PdfName && family.value == 'DeviceGray';
    }
    return false;
  }

  /// Desteklenen renk uzayının bileşen sayısı (1 ya da 3); değilse `null`.
  int? _components(Object? value) {
    final cs = doc.resolve(value);
    if (cs is PdfName) {
      return switch (cs.value) {
        'DeviceRGB' || 'RGB' => 3,
        'DeviceGray' || 'G' => 1,
        _ => null,
      };
    }
    if (cs is List && cs.isNotEmpty) {
      final family = doc.resolve(cs.first);
      if (family is! PdfName) return null;
      switch (family.value) {
        case 'CalRGB' || 'DeviceRGB':
          return 3;
        case 'CalGray' || 'DeviceGray':
          return 1;
        case 'ICCBased':
          if (cs.length < 2) return null;
          final profile = doc.resolve(cs[1]);
          if (profile is! PdfStream) return null;
          final n = asInt(doc.resolve(profile.dict['N']));
          return n == 1 || n == 3 ? n : null;
      }
    }
    return null; // Indexed, CMYK, Separation, DeviceN, Lab...
  }

  static img.Image? _fromPixels(Uint8List pixels, int w, int h, int components) {
    final need = w * h * components;
    if (pixels.length < need) return null;
    return img.Image.fromBytes(
      width: w,
      height: h,
      bytes: pixels.buffer,
      bytesOffset: pixels.offsetInBytes,
      numChannels: components,
    );
  }

  /// Fotoğraf mı (çok renkli) yoksa çizim/ekran görüntüsü mü? Örneklenen piksellerde
  /// farklı renk sayısına bakılır; çizimler JPEG'de bozulur ve büyür.
  static bool _looksLikePhoto(img.Image image, int components) {
    final stepX = math.max(1, image.width ~/ 64);
    final stepY = math.max(1, image.height ~/ 64);
    final colors = <int>{};
    var samples = 0;
    for (var y = stepY ~/ 2; y < image.height; y += stepY) {
      for (var x = stepX ~/ 2; x < image.width; x += stepX) {
        final p = image.getPixel(x, y);
        colors.add(components == 1 ? p.r.toInt() : (p.r.toInt() << 16) | (p.g.toInt() << 8) | p.b.toInt());
        samples++;
      }
    }
    if (samples < 64) return false;
    return components == 1 ? colors.length >= 128 : colors.length >= math.min(1024, samples ~/ 4);
  }
}

class _Plan {
  const _Plan(this.source, this.width, this.height, this.components, this.predictor, this.plainGray);

  final _Source source;
  final int width;
  final int height;
  final int components;
  final int predictor;

  /// Kalibrasyonsuz gri (DeviceGray)?
  final bool plainGray;
}

class _JpegInfo {
  const _JpegInfo(this.width, this.height, this.components);

  final int width;
  final int height;
  final int components;
}

/// JPEG başlığından (SOF) boyut ve bileşen sayısı. Desteklenmeyen kodlamada `null`.
_JpegInfo? _jpegInfo(Uint8List b) {
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
  var p = 2;
  while (p + 4 <= b.length) {
    if (b[p] != 0xFF) return null;
    final marker = b[p + 1];
    if (marker == 0xFF) {
      p++;
      continue;
    }
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) {
      p += 2;
      continue;
    }
    if (marker == 0xD9 || marker == 0xDA) return null; // SOF'tan önce SOS/EOI
    final len = (b[p + 2] << 8) | b[p + 3];
    if (marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC) {
      // Yalnızca taban (C0), genişletilmiş (C1) ve aşamalı (C2) Huffman.
      if (marker > 0xC2 || p + 10 > b.length) return null;
      if (b[p + 4] != 8) return null; // 8 bit hassasiyet
      final height = (b[p + 5] << 8) | b[p + 6];
      final width = (b[p + 7] << 8) | b[p + 8];
      return _JpegInfo(width, height, b[p + 9]);
    }
    p += 2 + len;
  }
  return null;
}

/// SOS'tan önceki EXIF (APP1 "Exif\0") bölümlerini atar.
Uint8List _stripExif(Uint8List b) {
  final out = BytesBuilder(copy: false)..add(Uint8List.sublistView(b, 0, 2));
  var p = 2;
  while (p + 4 <= b.length) {
    if (b[p] != 0xFF) break;
    final marker = b[p + 1];
    if (marker == 0xDA || marker == 0xD9) break;
    if (marker == 0xFF || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) {
      out.add(Uint8List.sublistView(b, p, p + (marker == 0xFF ? 1 : 2)));
      p += marker == 0xFF ? 1 : 2;
      continue;
    }
    final len = (b[p + 2] << 8) | b[p + 3];
    final end = math.min(b.length, p + 2 + len);
    final isExif = marker == 0xE1 &&
        len >= 8 &&
        b[p + 4] == 0x45 && // E
        b[p + 5] == 0x78 && // x
        b[p + 6] == 0x69 && // i
        b[p + 7] == 0x66; // f
    if (!isExif) out.add(Uint8List.sublistView(b, p, end));
    p = end;
  }
  if (p < b.length) out.add(Uint8List.sublistView(b, p));
  return out.takeBytes();
}
