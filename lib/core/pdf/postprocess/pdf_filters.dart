import 'dart:io';
import 'dart:typed_data';

import 'pdf_objects.dart';

/// Akış filtreleri için küçük yardımcılar (yalnızca FlateDecode + öngörücüler).

/// zlib (FlateDecode) açma. Bozuk veride [PdfFormatException].
Uint8List inflateBytes(List<int> data) {
  try {
    final out = ZLibDecoder().convert(data);
    return out is Uint8List ? out : Uint8List.fromList(out);
  } catch (e) {
    throw PdfFormatException('Flate verisi açılamadı: $e');
  }
}

/// zlib açma, ama çıktı [maxOutput] baytı aşarsa durur ve [PdfFormatException] fırlatır.
///
/// Küçük bir akış gigabaytlarca sıfıra açılabilir ("zip bombası"); resim verisi için
/// beklenen boyut bellidir, fazlası okunmaz (bellek taşması ve uygulamanın çökmesi önlenir).
Uint8List inflateBytesLimited(List<int> data, {required int maxOutput}) {
  final sink = _LimitedSink(maxOutput + 1);
  final input = ZLibDecoder().startChunkedConversion(sink);
  const step = 64 * 1024;
  try {
    for (var i = 0; i < data.length; i += step) {
      input.add(data.sublist(i, i + step > data.length ? data.length : i + step));
      if (sink.exceeded) throw const PdfFormatException('Açılan veri beklenenden büyük');
    }
    input.close();
  } on PdfFormatException {
    rethrow;
  } catch (e) {
    throw PdfFormatException('Flate verisi açılamadı: $e');
  }
  if (sink.exceeded) throw const PdfFormatException('Açılan veri beklenenden büyük');
  return sink.builder.takeBytes();
}

/// zlib (FlateDecode) sıkıştırma.
Uint8List deflateBytes(List<int> data, {int level = 6}) {
  final out = ZLibEncoder(level: level).convert(data);
  return out is Uint8List ? out : Uint8List.fromList(out);
}

/// Parçalar halinde sıkıştırır; çıktı [limit] baytı aşarsa vazgeçip `null` döndürür
/// (sıkıştırma kazanç sağlamayacaksa bellek boşa harcanmaz).
Uint8List? deflateChunks(void Function(void Function(Uint8List chunk) add) produce, {required int limit, int level = 6}) {
  final sink = _LimitedSink(limit);
  final input = ZLibEncoder(level: level).startChunkedConversion(sink);
  try {
    produce((chunk) {
      if (sink.exceeded) throw const _LimitExceeded();
      input.add(chunk);
    });
    input.close();
  } on _LimitExceeded {
    return null;
  }
  if (sink.exceeded) return null;
  return sink.builder.takeBytes();
}

class _LimitExceeded implements Exception {
  const _LimitExceeded();
}

class _LimitedSink implements Sink<List<int>> {
  _LimitedSink(this.limit);

  final int limit;
  final BytesBuilder builder = BytesBuilder(copy: false);
  bool exceeded = false;

  @override
  void add(List<int> data) {
    if (exceeded) return;
    builder.add(data is Uint8List ? data : Uint8List.fromList(data));
    if (builder.length >= limit) {
      exceeded = true;
      builder.clear();
    }
  }

  @override
  void close() {}
}

/// `/DecodeParms` öngörücüsünü geri alır. 1 = yok; 2 = TIFF; 10–15 = PNG.
///
/// Geçersiz/eksik veride [PdfFormatException].
Uint8List undoPredictor(Uint8List data, {required int predictor, int colors = 1, int bitsPerComponent = 8, int columns = 1}) {
  if (predictor <= 1) return data;
  if (colors < 1 || colors > 32 || columns < 1 || !const [1, 2, 4, 8, 16].contains(bitsPerComponent)) {
    throw const PdfFormatException('Geçersiz öngörücü parametreleri');
  }
  final bpp = (colors * bitsPerComponent + 7) ~/ 8;
  final rowBytes = (colors * bitsPerComponent * columns + 7) ~/ 8;
  if (predictor == 2) {
    if (bitsPerComponent != 8) throw const PdfFormatException('TIFF öngörücüsü yalnızca 8 bit için');
    final out = Uint8List.fromList(data);
    for (var row = 0; row + rowBytes <= out.length; row += rowBytes) {
      for (var i = bpp; i < rowBytes; i++) {
        out[row + i] = (out[row + i] + out[row + i - bpp]) & 0xFF;
      }
    }
    return out;
  }
  if (predictor < 10 || predictor > 15) throw PdfFormatException('Desteklenmeyen öngörücü $predictor');
  final rows = data.length ~/ (rowBytes + 1);
  final out = Uint8List(rows * rowBytes);
  var prev = Uint8List(rowBytes);
  for (var r = 0; r < rows; r++) {
    final inOff = r * (rowBytes + 1);
    final type = data[inOff];
    final cur = Uint8List.sublistView(out, r * rowBytes, (r + 1) * rowBytes);
    for (var i = 0; i < rowBytes; i++) {
      final x = data[inOff + 1 + i];
      final a = i >= bpp ? cur[i - bpp] : 0;
      final b = prev[i];
      final c = i >= bpp ? prev[i - bpp] : 0;
      int v;
      switch (type) {
        case 0:
          v = x;
        case 1:
          v = x + a;
        case 2:
          v = x + b;
        case 3:
          v = x + ((a + b) >> 1);
        case 4:
          final p = a + b - c;
          final pa = (p - a).abs();
          final pb = (p - b).abs();
          final pc = (p - c).abs();
          v = x + (pa <= pb && pa <= pc ? a : (pb <= pc ? b : c));
        default:
          throw PdfFormatException('Geçersiz PNG satır filtresi $type');
      }
      cur[i] = v & 0xFF;
    }
    prev = cur;
  }
  return out;
}

/// Tam sayı ya da tam sayıya çevrilebilir gerçel sayı.
int? asInt(Object? v) {
  if (v is int) return v;
  if (v is double && v.isFinite && v == v.roundToDouble()) return v.toInt();
  return null;
}
