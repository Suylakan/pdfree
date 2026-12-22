import 'dart:io';
import 'dart:typed_data';

import 'pdf_objects.dart';

/// Akış filtreleri: FlateDecode + öngörücüler, içerik akışları için ayrıca ASCII85,
/// ASCIIHex, LZW ve RunLength.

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

Never _tooLarge() => throw const PdfFormatException('Açılan veri beklenenden büyük');

/// ASCIIHexDecode.
Uint8List decodeAsciiHex(Uint8List data) {
  final out = BytesBuilder(copy: false);
  var high = -1;
  for (final c in data) {
    if (c == 0x3E) break;
    final v = c >= 0x30 && c <= 0x39
        ? c - 0x30
        : (c | 0x20) >= 0x61 && (c | 0x20) <= 0x66
        ? (c | 0x20) - 0x61 + 10
        : -1;
    if (v < 0) continue;
    if (high < 0) {
      high = v;
    } else {
      out.addByte(high << 4 | v);
      high = -1;
    }
  }
  if (high >= 0) out.addByte(high << 4);
  return out.takeBytes();
}

/// ASCII85Decode (ör. ReportLab ve eski Ghostscript çıktıları).
Uint8List decodeAscii85(Uint8List data) {
  final out = BytesBuilder(copy: false);
  var tuple = 0;
  var count = 0;
  void flush(int bytes) {
    for (var i = 0; i < bytes; i++) {
      out.addByte((tuple >> (24 - 8 * i)) & 0xFF);
    }
  }

  // İsteğe bağlı "<~" başlığı
  var i = data.length >= 2 && data[0] == 0x3C && data[1] == 0x7E ? 2 : 0;
  for (; i < data.length; i++) {
    final c = data[i];
    if (c == 0x7E) break; // "~>"
    if (c == 0x7A && count == 0) {
      out.add(const [0, 0, 0, 0]);
      continue;
    }
    if (c < 0x21 || c > 0x75) continue; // boşluk
    tuple = tuple * 85 + (c - 0x21);
    if (++count == 5) {
      flush(4);
      tuple = 0;
      count = 0;
    }
  }
  if (count > 1) {
    for (var k = count; k < 5; k++) {
      tuple = tuple * 85 + 84;
    }
    flush(count - 1);
  }
  return out.takeBytes();
}

/// RunLengthDecode.
Uint8List decodeRunLength(Uint8List data, {required int maxOutput}) {
  final out = BytesBuilder(copy: false);
  var i = 0;
  while (i < data.length) {
    final n = data[i++];
    if (n == 128) break;
    if (n < 128) {
      final end = i + n + 1 > data.length ? data.length : i + n + 1;
      out.add(Uint8List.sublistView(data, i, end));
      i = end;
    } else if (i < data.length) {
      out.add(Uint8List(257 - n)..fillRange(0, 257 - n, data[i++]));
    }
    if (out.length > maxOutput) _tooLarge();
  }
  return out.takeBytes();
}

/// LZWDecode (PDF 1.x'in eski içerik akışları).
Uint8List decodeLzw(Uint8List data, {required int maxOutput, bool earlyChange = true}) {
  final out = BytesBuilder(copy: false);
  final table = List<Uint8List?>.filled(4097, null);
  for (var i = 0; i < 256; i++) {
    table[i] = Uint8List(1)..[0] = i;
  }
  final early = earlyChange ? 1 : 0;
  var next = 258;
  var bits = 9;
  var buffer = 0;
  var available = 0;
  Uint8List? previous;
  for (final byte in data) {
    buffer = (buffer << 8 | byte) & 0xFFFFFFFF;
    available += 8;
    if (available < bits) continue;
    available -= bits;
    final code = (buffer >> available) & ((1 << bits) - 1);
    if (code == 256) {
      next = 258;
      bits = 9;
      previous = null;
      continue;
    }
    if (code == 257) break;
    final Uint8List entry;
    if (code < next && table[code] != null && (code < 256 || code >= 258)) {
      entry = table[code]!;
    } else if (code == next && previous != null) {
      entry = Uint8List(previous.length + 1)
        ..setAll(0, previous)
        ..[previous.length] = previous[0];
    } else {
      throw const PdfFormatException('LZW verisi bozuk');
    }
    out.add(entry);
    if (out.length > maxOutput) _tooLarge();
    if (previous != null && next < 4096) {
      table[next++] = Uint8List(previous.length + 1)
        ..setAll(0, previous)
        ..[previous.length] = entry[0];
    }
    previous = entry;
    bits = next + early >= 2048
        ? 12
        : next + early >= 1024
        ? 11
        : next + early >= 512
        ? 10
        : 9;
  }
  return out.takeBytes();
}
