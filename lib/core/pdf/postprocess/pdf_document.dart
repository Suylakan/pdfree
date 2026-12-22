import 'dart:io';
import 'dart:typed_data';

import 'pdf_filters.dart';
import 'pdf_objects.dart';
import 'pdf_parser.dart';

/// Çapraz başvuru (xref) kaydı.
class XrefEntry {
  const XrefEntry.free(this.gen)
      : offset = -1,
        streamNum = -1,
        index = 0,
        inUse = false;

  const XrefEntry.offset(this.offset, this.gen)
      : streamNum = -1,
        index = 0,
        inUse = true;

  const XrefEntry.compressed(this.streamNum, this.index)
      : offset = -1,
        gen = 0,
        inUse = true;

  final bool inUse;
  final int offset;
  final int gen;

  /// Nesne akışı (ObjStm) içindeyse akışın numarası; değilse -1.
  final int streamNum;
  final int index;

  bool get compressed => streamNum >= 0;
}

/// Okunan PDF: xref tablosu, trailer ve isteğe bağlı nesne yükleme.
///
/// Sözlükler ayrıştırıldıkça bellekte tutulur; akış verileri diskte kalır
/// ([PdfStream.offset]/[PdfStream.length]) ve gerektiğinde okunur.
class PdfInputDocument {
  PdfInputDocument._(RandomAccessFile raf)
      : _raf = raf,
        source = FileByteSource(raf);

  /// Dosyayı açar, xref'i okur (bozuksa doğrusal taramaya düşer).
  /// Şifreli dosyada [PdfFormatException].
  static PdfInputDocument open(String path) {
    final RandomAccessFile raf;
    try {
      raf = File(path).openSync();
    } on FileSystemException catch (e) {
      throw PdfFormatException('Dosya açılamadı: ${e.message}');
    }
    final doc = PdfInputDocument._(raf);
    try {
      doc._load();
      return doc;
    } catch (_) {
      doc.close();
      rethrow;
    }
  }

  /// Bellekteki baytlardan (testler için).
  static PdfInputDocument fromSource(PdfByteSource source) {
    final doc = PdfInputDocument._memory(source);
    doc._load();
    return doc;
  }

  PdfInputDocument._memory(this.source) : _raf = null;

  final RandomAccessFile? _raf;
  final PdfByteSource source;

  /// Başlıktaki sürüm (ör. "1.7").
  String version = '1.4';

  final Map<int, XrefEntry> entries = {};
  PdfDict trailer = PdfDict();

  /// xref kullanılamadı ve nesneler doğrusal taramayla bulundu.
  bool usedFallbackScan = false;

  final Map<int, Object?> _cache = {};
  final Set<int> _loading = {};
  final Map<int, _ObjectStream> _objectStreams = {};

  static final List<int> _startxref = 'startxref'.codeUnits;
  static final List<int> _objKeyword = 'obj'.codeUnits;
  static final List<int> _trailerKeyword = 'trailer'.codeUnits;

  void close() {
    _raf?.closeSync();
  }

  /// Kullanımdaki (in-use) nesne sayısı.
  int get inUseCount => entries.values.where((e) => e.inUse).length;

  /// En büyük nesne numarası (kullanımda olanlar).
  int get maxObjectNumber {
    var max = 0;
    entries.forEach((objNum, e) {
      if (e.inUse && objNum > max) max = objNum;
    });
    return max;
  }

  int genOf(int num) {
    final e = entries[num];
    return e == null || !e.inUse ? 0 : e.gen;
  }

  // ------------------------------------------------------------------ Yükleme

  void _load() {
    _readHeader();
    try {
      _readXrefChain();
      _validateOffsets();
    } on Object {
      // xref bozuk / yok: tüm dosyayı tarayarak nesneleri bul.
      _scanLinearly();
    }
    if (trailer['Encrypt'] != null) {
      throw const PdfFormatException('PDF şifreli; önce şifresi kaldırılmalı');
    }
    if (trailer['Root'] is! PdfRef) throw const PdfFormatException('Katalog (/Root) bulunamadı');
  }

  void _readHeader() {
    final head = source.read(0, 1024);
    final at = MemoryByteSource(head).indexOf('%PDF-'.codeUnits, 0);
    if (at < 0) throw const PdfFormatException('PDF başlığı bulunamadı');
    final m = RegExp(r'^%PDF-(\d)\.(\d)').firstMatch(String.fromCharCodes(head.sublist(at, (at + 16).clamp(0, head.length))));
    if (m == null) throw const PdfFormatException('PDF sürümü okunamadı');
    version = '${m.group(1)}.${m.group(2)}';
  }

  void _readXrefChain() {
    final tailStart = source.length - 4096 < 0 ? 0 : source.length - 4096;
    final at = source.lastIndexOf(_startxref, tailStart, source.length);
    if (at < 0) throw const PdfFormatException('startxref yok');
    final parser = PdfParser(source, at + _startxref.length)..skipWhitespace();
    var offset = parser.readUnsigned();
    final seen = <int>{};
    var first = true;
    while (true) {
      if (!seen.add(offset)) break;
      final section = _readXrefSection(offset);
      if (first) {
        trailer = section;
        first = false;
      } else {
        // Eski trailer'lar yalnızca eksik anahtarları tamamlar.
        for (final key in const ['Root', 'Info', 'ID', 'Encrypt']) {
          if (!trailer.containsKey(key) && section.containsKey(key)) trailer[key] = section[key]!;
        }
      }
      final prev = asInt(section['Prev']);
      if (prev == null) break;
      offset = prev;
    }
  }

  /// Bir xref bölümünü (klasik tablo ya da xref akışı) okur, trailer sözlüğünü döndürür.
  PdfDict _readXrefSection(int offset) {
    if (offset <= 0 || offset >= source.length) throw const PdfFormatException('xref konumu geçersiz');
    final parser = PdfParser(source, offset)..skipWhitespace();
    if (parser.peekKeyword() == 'xref') {
      parser.readKeyword();
      while (true) {
        parser.skipWhitespace();
        if (parser.peekKeyword() == 'trailer') break;
        final start = parser.readUnsigned();
        parser.skipWhitespace();
        final count = parser.readUnsigned();
        for (var i = 0; i < count; i++) {
          parser.skipWhitespace();
          final off = parser.readUnsigned();
          parser.skipWhitespace();
          final gen = parser.readUnsigned();
          parser.skipWhitespace();
          final type = parser.readKeyword();
          if (type != 'n' && type != 'f') throw const PdfFormatException('xref kaydı bozuk');
          final num = start + i;
          if (entries.containsKey(num)) continue; // yeni bölüm önceliklidir
          entries[num] = type == 'n' ? XrefEntry.offset(off, gen) : XrefEntry.free(gen);
        }
      }
      parser.readKeyword(); // trailer
      final dict = parser.parseObject();
      if (dict is! PdfDict) throw const PdfFormatException('trailer sözlük değil');
      // Karma dosya: ek xref akışı.
      final xrefStm = asInt(dict['XRefStm']);
      if (xrefStm != null) {
        try {
          _readXrefStream(xrefStm);
        } on PdfFormatException {
          // Ek akış okunamazsa yalnız tabloyla devam.
        }
      }
      return dict;
    }
    return _readXrefStream(offset);
  }

  PdfDict _readXrefStream(int offset) {
    final parsed = PdfParser(source, offset).parseIndirect(resolveLength: _resolveLengthDuringLoad);
    final stream = parsed.value;
    if (stream is! PdfStream || stream.dict.nameOf('Type') != 'XRef') {
      throw const PdfFormatException('xref akışı bekleniyordu');
    }
    final dict = stream.dict;
    final w = dict['W'];
    if (w is! List || w.length < 3) throw const PdfFormatException('xref akışında /W yok');
    final widths = [for (final x in w.take(3)) asInt(x) ?? -1];
    if (widths.any((x) => x < 0 || x > 8)) throw const PdfFormatException('xref akışında /W geçersiz');
    final size = asInt(dict['Size']) ?? 0;
    final index = dict['Index'];
    final ranges = <int>[];
    if (index is List) {
      for (final x in index) {
        ranges.add(asInt(x) ?? 0);
      }
    } else {
      ranges.addAll([0, size]);
    }
    final data = decodeStream(stream);
    final rowLen = widths[0] + widths[1] + widths[2];
    var p = 0;
    int field(int width) {
      var v = 0;
      for (var k = 0; k < width; k++) {
        v = (v << 8) | data[p++];
      }
      return v;
    }

    for (var r = 0; r + 1 < ranges.length; r += 2) {
      final start = ranges[r];
      final count = ranges[r + 1];
      for (var i = 0; i < count; i++) {
        if (p + rowLen > data.length) throw const PdfFormatException('xref akışı kısa');
        final type = widths[0] == 0 ? 1 : field(widths[0]);
        final f2 = field(widths[1]);
        final f3 = field(widths[2]);
        final num = start + i;
        if (entries.containsKey(num)) continue;
        switch (type) {
          case 0:
            entries[num] = XrefEntry.free(f3);
          case 1:
            entries[num] = XrefEntry.offset(f2, f3);
          case 2:
            entries[num] = XrefEntry.compressed(f2, f3);
        }
      }
    }
    return dict;
  }

  int? _resolveLengthDuringLoad(Object value) {
    if (value is PdfRef) {
      final e = entries[value.num];
      if (e == null || !e.inUse || e.compressed) return null;
      final v = getObject(value.num);
      return asInt(v);
    }
    return asInt(value);
  }

  /// Her xref ofsetinde gerçekten "N G obj" var mı? Yoksa tablo güvenilmez.
  void _validateOffsets() {
    var count = 0;
    entries.forEach((objNum, e) {
      if (!e.inUse) return;
      count++;
      if (e.compressed) {
        final host = entries[e.streamNum];
        if (host == null || !host.inUse || host.compressed) throw const PdfFormatException('ObjStm kaydı bozuk');
        return;
      }
      if (e.offset <= 0 || e.offset >= source.length) throw const PdfFormatException('xref ofseti dosya dışında');
      final (n, _) = PdfParser(source, e.offset).parseObjectHeader();
      if (n != objNum) throw const PdfFormatException('xref ofseti yanlış nesneyi gösteriyor');
    });
    if (count == 0) throw const PdfFormatException('xref boş');
    _cache.clear();
  }

  // ------------------------------------------------------------------ Doğrusal tarama

  void _scanLinearly() {
    usedFallbackScan = true;
    entries.clear();
    _cache.clear();
    _objectStreams.clear();
    final trailers = <(int, PdfDict)>[];
    final catalogs = <int>[];
    final objStreams = <int>[];
    var pos = 0;
    var nextTrailer = source.indexOf(_trailerKeyword, 0);
    while (true) {
      final objAt = source.indexOf(_objKeyword, pos);
      // Arada kalan "trailer" sözcükleri.
      while (nextTrailer >= 0 && (objAt < 0 || nextTrailer < objAt)) {
        if (nextTrailer >= pos) {
          try {
            final parser = PdfParser(source, nextTrailer + _trailerKeyword.length);
            final dict = parser.parseObject();
            if (dict is PdfDict) trailers.add((nextTrailer, dict));
          } on PdfFormatException {
            // bozuk trailer: atla
          }
        }
        nextTrailer = source.indexOf(_trailerKeyword, nextTrailer + _trailerKeyword.length);
      }
      if (objAt < 0) break;
      final header = _headerBefore(objAt);
      if (header == null) {
        pos = objAt + 3;
        continue;
      }
      final (start, num, gen) = header;
      try {
        final parsed = PdfParser(source, start).parseIndirect(resolveLength: _resolveLengthDuringLoad);
        entries[num] = XrefEntry.offset(start, gen); // son tanım kazanır
        final value = parsed.value;
        final dict = value is PdfStream ? value.dict : (value is PdfDict ? value : null);
        final type = dict?.nameOf('Type');
        if (type == 'Catalog') catalogs.add(num);
        if (type == 'ObjStm' && value is PdfStream) objStreams.add(num);
        if (type == 'XRef' && dict != null && dict['Root'] != null) trailers.add((start, dict));
        pos = parsed.end > objAt + 3 ? parsed.end : objAt + 3;
      } on PdfFormatException {
        pos = objAt + 3;
      }
    }

    // Nesne akışlarının içindekiler (doğrudan tanımı olmayanlar).
    for (final streamNum in objStreams) {
      try {
        final os = _objectStream(streamNum);
        for (var i = 0; i < os.numbers.length; i++) {
          final n = os.numbers[i];
          if (!entries.containsKey(n)) entries[n] = XrefEntry.compressed(streamNum, i);
        }
      } on PdfFormatException {
        // okunamayan ObjStm: atla
      }
    }

    trailers.sort((a, b) => a.$1.compareTo(b.$1));
    PdfDict? best;
    for (final (_, dict) in trailers.reversed) {
      if (dict['Root'] is PdfRef) {
        best = dict;
        break;
      }
    }
    if (best == null && catalogs.isNotEmpty) {
      best = PdfDict({'Root': PdfRef(catalogs.last, genOf(catalogs.last))});
    }
    if (best == null) throw const PdfFormatException('PDF yapısı çözülemedi (katalog yok)');
    trailer = best;
    _cache.clear();
  }

  /// "obj" sözcüğünün önünde "N G " var mı? Varsa (başlangıç, N, G).
  (int, int, int)? _headerBefore(int objAt) {
    final after = source.byteAt(objAt + 3);
    if (after >= 0 && pdfIsRegular(after)) return null;
    var p = objAt - 1;
    var ws = 0;
    while (p >= 0 && pdfIsWhite(source.byteAt(p))) {
      p--;
      ws++;
    }
    if (ws == 0) return null;
    final genEnd = p + 1;
    while (p >= 0 && _digit(source.byteAt(p))) {
      p--;
    }
    if (p + 1 == genEnd || genEnd - (p + 1) > 5) return null;
    final gen = int.parse(String.fromCharCodes(source.read(p + 1, genEnd - p - 1)));
    ws = 0;
    while (p >= 0 && pdfIsWhite(source.byteAt(p))) {
      p--;
      ws++;
    }
    if (ws == 0) return null;
    final numEnd = p + 1;
    while (p >= 0 && _digit(source.byteAt(p))) {
      p--;
    }
    if (p + 1 == numEnd || numEnd - (p + 1) > 10) return null;
    if (p >= 0 && pdfIsRegular(source.byteAt(p))) return null;
    final num = int.parse(String.fromCharCodes(source.read(p + 1, numEnd - p - 1)));
    return (p + 1, num, gen);
  }

  static bool _digit(int c) => c >= 0x30 && c <= 0x39;

  // ------------------------------------------------------------------ Nesneler

  /// [num] numaralı nesne (akışsa [PdfStream]); yoksa / boşsa `null`.
  Object? getObject(int num) {
    if (_cache.containsKey(num)) return _cache[num];
    final e = entries[num];
    if (e == null || !e.inUse) {
      _cache[num] = null;
      return null;
    }
    if (!_loading.add(num)) throw PdfFormatException('Döngüsel nesne başvurusu ($num)');
    try {
      Object value;
      if (e.compressed) {
        value = _objectStream(e.streamNum).objectAt(e.index, num);
      } else {
        final parsed = PdfParser(source, e.offset).parseIndirect(resolveLength: _resolveLengthDuringLoad);
        if (parsed.num != num) throw PdfFormatException('Nesne $num beklenen yerde değil');
        value = parsed.value;
      }
      // "N 0 obj null endobj" (PDFium silinen sayfayı böyle bırakır) nesnenin
      // olmamasıyla eşdeğerdir (ISO 32000-2, 7.3.10): eksik nesne sayılır.
      final result = value is PdfNull ? null : value;
      _cache[num] = result;
      return result;
    } finally {
      _loading.remove(num);
    }
  }

  /// Başvuruları (zincirleme dahil) çözer.
  Object? resolve(Object? value) {
    var v = value;
    for (var i = 0; i < 32 && v is PdfRef; i++) {
      v = getObject(v.num);
    }
    return v is PdfRef ? null : v;
  }

  /// Çözülmüş sözlük (akışsa sözlüğü); değilse `null`.
  PdfDict? resolveDict(Object? value) {
    final v = resolve(value);
    if (v is PdfDict) return v;
    if (v is PdfStream) return v.dict;
    return null;
  }

  /// Akışın kodlanmış (ham) verisi.
  Uint8List readRaw(PdfStream stream) {
    final data = stream.data;
    if (data != null) return data;
    if (stream.length == 0) return Uint8List(0);
    final out = source.read(stream.offset, stream.length);
    if (out.length != stream.length) throw const PdfFormatException('Akış verisi dosyada eksik');
    return out;
  }

  /// Ham veriyi parça parça verir (büyük akışlar belleğe alınmaz).
  void readRawChunks(PdfStream stream, void Function(Uint8List chunk) onChunk) {
    final data = stream.data;
    if (data != null) {
      if (data.isNotEmpty) onChunk(data);
      return;
    }
    final src = source;
    if (src is FileByteSource) {
      src.readChunks(stream.offset, stream.length, onChunk);
    } else if (stream.length > 0) {
      onChunk(readRaw(stream));
    }
  }

  /// Yalnızca FlateDecode (+öngörücü) ile kodlanmış akışları çözer (ObjStm / XRef için).
  Uint8List decodeStream(PdfStream stream) {
    final filters = filterNames(resolve(stream.dict['Filter']));
    var data = readRaw(stream);
    if (filters.isEmpty) return data;
    if (filters.length != 1 || (filters[0] != 'FlateDecode' && filters[0] != 'Fl')) {
      throw PdfFormatException('Desteklenmeyen filtre: ${filters.join(',')}');
    }
    data = inflateBytes(data);
    var parms = resolve(stream.dict['DecodeParms']);
    if (parms is List && parms.isNotEmpty) parms = resolve(parms.first);
    if (parms is PdfDict) {
      final predictor = asInt(resolve(parms['Predictor'])) ?? 1;
      if (predictor > 1) {
        data = undoPredictor(
          data,
          predictor: predictor,
          colors: asInt(resolve(parms['Colors'])) ?? 1,
          bitsPerComponent: asInt(resolve(parms['BitsPerComponent'])) ?? 8,
          columns: asInt(resolve(parms['Columns'])) ?? 1,
        );
      }
    }
    return data;
  }

  /// İçerik akışını çözer: Flate, ASCII85, ASCIIHex, LZW, RunLength zincirleri.
  /// Çıktı [maxOutput] baytı aşarsa ya da filtre desteklenmiyorsa [PdfFormatException].
  Uint8List decodeContent(PdfStream stream, {int maxOutput = 128 * 1024 * 1024}) {
    final filters = filterNames(resolve(stream.dict['Filter']));
    final parmsValue = resolve(stream.dict['DecodeParms']) ?? resolve(stream.dict['DP']);
    var data = readRaw(stream);
    for (var i = 0; i < filters.length; i++) {
      final parms = parmsValue is List
          ? (i < parmsValue.length ? resolve(parmsValue[i]) : null)
          : (i == 0 ? parmsValue : null);
      int parm(String key, int fallback) => parms is PdfDict ? asInt(resolve(parms[key])) ?? fallback : fallback;
      switch (filters[i]) {
        case 'FlateDecode' || 'Fl':
          data = inflateBytesLimited(data, maxOutput: maxOutput);
        case 'LZWDecode' || 'LZW':
          data = decodeLzw(data, maxOutput: maxOutput, earlyChange: parm('EarlyChange', 1) != 0);
        case 'ASCII85Decode' || 'A85':
          data = decodeAscii85(data);
        case 'ASCIIHexDecode' || 'AHx':
          data = decodeAsciiHex(data);
        case 'RunLengthDecode' || 'RL':
          data = decodeRunLength(data, maxOutput: maxOutput);
        default:
          throw PdfFormatException('Desteklenmeyen filtre: ${filters[i]}');
      }
      final predictor = parm('Predictor', 1);
      if (predictor > 1) {
        data = undoPredictor(
          data,
          predictor: predictor,
          colors: parm('Colors', 1),
          bitsPerComponent: parm('BitsPerComponent', 8),
          columns: parm('Columns', 1),
        );
      }
    }
    return data;
  }

  /// Belgeye yeni bir akış ekler (sıkıştırılmış olarak yazılır); başvurusunu döndürür.
  PdfRef addStream(Uint8List data) {
    final num = maxObjectNumber + 1;
    final packed = deflateBytes(data);
    entries[num] = const XrefEntry.offset(-1, 0);
    _cache[num] = PdfStream(
      PdfDict({'Filter': const PdfName('FlateDecode'), 'Length': packed.length}),
      length: packed.length,
      data: packed,
    );
    return PdfRef(num, 0);
  }

  _ObjectStream _objectStream(int num) {
    final cached = _objectStreams[num];
    if (cached != null) return cached;
    final stream = getObject(num);
    if (stream is! PdfStream || stream.dict.nameOf('Type') != 'ObjStm') {
      throw PdfFormatException('Nesne akışı $num okunamadı');
    }
    final n = asInt(stream.dict['N']) ?? 0;
    final first = asInt(stream.dict['First']) ?? 0;
    final data = decodeStream(stream);
    final parser = PdfParser(MemoryByteSource(data));
    final numbers = <int>[];
    final offsets = <int>[];
    for (var i = 0; i < n; i++) {
      parser.skipWhitespace();
      numbers.add(parser.readUnsigned());
      parser.skipWhitespace();
      offsets.add(parser.readUnsigned());
    }
    return _objectStreams[num] = _ObjectStream(data, first, numbers, offsets);
  }
}

class _ObjectStream {
  _ObjectStream(this.data, this.first, this.numbers, this.offsets);

  final Uint8List data;
  final int first;
  final List<int> numbers;
  final List<int> offsets;

  Object objectAt(int index, int expectedNum) {
    if (index < 0 || index >= numbers.length || numbers[index] != expectedNum) {
      // Dizin tutmuyorsa numaradan bul.
      index = numbers.indexOf(expectedNum);
      if (index < 0) throw PdfFormatException('Nesne $expectedNum nesne akışında yok');
    }
    final parser = PdfParser(MemoryByteSource(data), first + offsets[index]);
    final value = parser.parseObject();
    if (value is PdfDict) {
      // Nesne akışında akış nesnesi olamaz; "stream" gelirse bozuk.
      parser.skipWhitespace();
      if (parser.peekKeyword() == 'stream') throw const PdfFormatException('Nesne akışında akış nesnesi');
    }
    return value;
  }
}
