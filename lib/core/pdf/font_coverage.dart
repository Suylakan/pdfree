import 'dart:typed_data';

/// Bir TrueType / OpenType fontun hangi karakterleri çizebildiği (cmap tablosundan).
///
/// Fontta olmayan karakter PDF'e kutu olarak yazılıp metinden kaybolur; bu yüzden
/// yazmadan önce bakılır.
class FontCoverage {
  const FontCoverage._(this._ranges);

  /// Hiçbir karakter bilinmiyor (font okunamadı): denetim yapılmaz.
  static const unknown = FontCoverage._([]);

  /// Sıralı [ilk, son] kod noktası aralıkları.
  final List<(int, int)> _ranges;

  /// [rune] çizilebilir mi? (Font okunamadıysa hep `true`.)
  bool has(int rune) {
    if (_ranges.isEmpty) return true;
    var low = 0;
    var high = _ranges.length - 1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final (first, last) = _ranges[mid];
      if (rune < first) {
        high = mid - 1;
      } else if (rune > last) {
        low = mid + 1;
      } else {
        return true;
      }
    }
    return false;
  }

  /// [text] içindeki çizilemeyen karakterler (yinelenmeden, sırayla).
  String missingIn(String text) => String.fromCharCodes({
    for (final rune in text.runes)
      if (rune >= 0x20 && !has(rune)) rune,
  });

  factory FontCoverage.parse(Uint8List font) {
    try {
      return FontCoverage._(_parse(ByteData.sublistView(font)));
    } on RangeError {
      return unknown;
    }
  }

  static List<(int, int)> _parse(ByteData data) {
    final tables = data.getUint16(4);
    for (var t = 0; t < tables; t++) {
      final record = 12 + t * 16;
      if (data.getUint32(record) != 0x636D6170) continue; // 'cmap'
      final cmap = data.getUint32(record + 8);
      // Unicode alt tabloları: önce tam aralık (biçim 12), sonra BMP (biçim 4).
      int? format4;
      int? format12;
      for (var i = 0; i < data.getUint16(cmap + 2); i++) {
        final platform = data.getUint16(cmap + 4 + i * 8);
        final encoding = data.getUint16(cmap + 6 + i * 8);
        final unicode = platform == 0 || (platform == 3 && (encoding == 1 || encoding == 10));
        if (!unicode) continue;
        final at = cmap + data.getUint32(cmap + 8 + i * 8);
        final format = data.getUint16(at);
        if (format == 4) format4 = at;
        if (format == 12) format12 = at;
      }
      if (format12 != null) return _format12(data, format12);
      if (format4 != null) return _format4(data, format4);
    }
    return const [];
  }

  static List<(int, int)> _format12(ByteData data, int at) => [
    for (var i = 0; i < data.getUint32(at + 12); i++)
      (data.getUint32(at + 16 + i * 12), data.getUint32(at + 20 + i * 12)),
  ];

  static List<(int, int)> _format4(ByteData data, int at) {
    final segments = data.getUint16(at + 6) ~/ 2;
    final ends = at + 14;
    final starts = ends + segments * 2 + 2;
    final deltas = starts + segments * 2;
    final offsets = deltas + segments * 2;
    final ranges = <(int, int)>[];
    for (var s = 0; s < segments; s++) {
      final end = data.getUint16(ends + s * 2);
      final start = data.getUint16(starts + s * 2);
      if (start == 0xFFFF) continue;
      final offset = data.getUint16(offsets + s * 2);
      if (offset == 0) {
        ranges.add((start, end));
        continue;
      }
      // Aralıkta glifi 0 olan (eksik) karakterler olabilir: tek tek bakılır.
      for (var c = start; c <= end; c++) {
        if (data.getUint16(offsets + s * 2 + offset + (c - start) * 2) != 0) ranges.add((c, c));
      }
    }
    return ranges;
  }
}
