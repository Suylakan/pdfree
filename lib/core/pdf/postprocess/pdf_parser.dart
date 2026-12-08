import 'dart:io';
import 'dart:typed_data';

import 'pdf_objects.dart';

/// Rastgele erişimli bayt kaynağı (dosya ya da bellek).
abstract class PdfByteSource {
  int get length;

  /// [pos] konumundaki bayt; dışarıdaysa -1.
  int byteAt(int pos);

  /// [pos]'tan en çok [count] bayt (dosya sonunda kısalır).
  Uint8List read(int pos, int count);

  /// [pattern]'in [from] (dahil) ile [end] (hariç) arasındaki ilk konumu; yoksa -1.
  int indexOf(List<int> pattern, int from, [int? end]) {
    final limit = (end ?? length) - pattern.length;
    final first = pattern[0];
    for (var i = from < 0 ? 0 : from; i <= limit; i++) {
      if (byteAt(i) != first) continue;
      var ok = true;
      for (var k = 1; k < pattern.length; k++) {
        if (byteAt(i + k) != pattern[k]) {
          ok = false;
          break;
        }
      }
      if (ok) return i;
    }
    return -1;
  }

  /// [pattern]'in [from] ile [end] (hariç) arasındaki SON konumu; yoksa -1.
  int lastIndexOf(List<int> pattern, int from, int end) {
    for (var i = end - pattern.length; i >= from && i >= 0; i--) {
      var ok = true;
      for (var k = 0; k < pattern.length; k++) {
        if (byteAt(i + k) != pattern[k]) {
          ok = false;
          break;
        }
      }
      if (ok) return i;
    }
    return -1;
  }
}

/// Bellekteki baytlar (testler, nesne akışları).
class MemoryByteSource extends PdfByteSource {
  MemoryByteSource(this.bytes);

  final Uint8List bytes;

  @override
  int get length => bytes.length;

  @override
  int byteAt(int pos) => pos >= 0 && pos < bytes.length ? bytes[pos] : -1;

  @override
  Uint8List read(int pos, int count) {
    final start = pos.clamp(0, bytes.length);
    final end = (pos + count).clamp(start, bytes.length);
    return Uint8List.sublistView(bytes, start, end);
  }
}

/// Dosyadan blok blok okuyan kaynak: 100+ MB dosyalar belleğe alınmaz.
class FileByteSource extends PdfByteSource {
  FileByteSource(this._raf) : length = _raf.lengthSync();

  static const int _blockSize = 64 * 1024;
  static const int _maxBlocks = 8;

  final RandomAccessFile _raf;

  @override
  final int length;

  // En son kullanılan blok (hızlı yol) + küçük LRU önbellek.
  int _start = -1;
  int _end = -1;
  Uint8List _block = Uint8List(0);
  final Map<int, Uint8List> _cache = {};

  @override
  int byteAt(int pos) {
    if (pos >= _start && pos < _end) return _block[pos - _start];
    if (pos < 0 || pos >= length) return -1;
    _load(pos ~/ _blockSize);
    return _block[pos - _start];
  }

  void _load(int index) {
    var block = _cache.remove(index);
    if (block == null) {
      final start = index * _blockSize;
      _raf.setPositionSync(start);
      block = _raf.readSync(_blockSize);
      if (_cache.length >= _maxBlocks) _cache.remove(_cache.keys.first);
    }
    _cache[index] = block; // LRU: sona taşı
    _block = block;
    _start = index * _blockSize;
    _end = _start + block.length;
  }

  @override
  Uint8List read(int pos, int count) {
    if (pos < 0 || pos >= length || count <= 0) return Uint8List(0);
    final n = count > length - pos ? length - pos : count;
    if (pos >= _start && pos + n <= _end) {
      return Uint8List.fromList(Uint8List.sublistView(_block, pos - _start, pos - _start + n));
    }
    _raf.setPositionSync(pos);
    final out = _raf.readSync(n);
    if (out.length != n) throw const PdfFormatException('Dosya okunamadı (beklenmeyen son)');
    return out;
  }

  /// Büyük aralıkları bloklar halinde okuyup [onChunk]'a verir.
  void readChunks(int pos, int count, void Function(Uint8List chunk) onChunk, {int chunkSize = 1 << 20}) {
    var remaining = count;
    var at = pos;
    while (remaining > 0) {
      final n = remaining < chunkSize ? remaining : chunkSize;
      _raf.setPositionSync(at);
      final chunk = _raf.readSync(n);
      if (chunk.length != n) throw const PdfFormatException('Akış verisi okunamadı (dosya kısa)');
      onChunk(chunk);
      at += n;
      remaining -= n;
    }
  }
}

/// Karakter sınıfları.
bool pdfIsWhite(int c) => c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C || c == 0x00;

bool pdfIsDelimiter(int c) =>
    c == 0x28 || // (
    c == 0x29 || // )
    c == 0x3C || // <
    c == 0x3E || // >
    c == 0x5B || // [
    c == 0x5D || // ]
    c == 0x7B || // {
    c == 0x7D || // }
    c == 0x2F || // /
    c == 0x25; // %

bool pdfIsRegular(int c) => c >= 0 && !pdfIsWhite(c) && !pdfIsDelimiter(c);

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

int _hexValue(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
  if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
  return -1;
}

/// `N G obj ... endobj` ayrıştırma sonucu.
class ParsedIndirect {
  ParsedIndirect(this.num, this.gen, this.value, this.end);

  final int num;
  final int gen;

  /// Değer ya da [PdfStream].
  final Object value;

  /// Nesnenin bittiği konum (endobj sonrası ya da en azından değerin sonu).
  final int end;
}

/// Doğrudan bayt kaynağı üzerinde çalışan özyinelemeli PDF ayrıştırıcı.
class PdfParser {
  PdfParser(this.src, [this.pos = 0]);

  final PdfByteSource src;
  int pos;

  static const int _maxDepth = 400;

  static final List<int> _endstream = 'endstream'.codeUnits;

  int _peek([int offset = 0]) => src.byteAt(pos + offset);

  Never _fail(String message) => throw PdfFormatException('$message (konum $pos)');

  /// Boşlukları ve yorumları atlar.
  void skipWhitespace() {
    while (true) {
      final c = src.byteAt(pos);
      if (c < 0) return;
      if (pdfIsWhite(c)) {
        pos++;
      } else if (c == 0x25) {
        // % yorumu satır sonuna kadar
        while (true) {
          final d = src.byteAt(pos);
          if (d < 0 || d == 0x0A || d == 0x0D) break;
          pos++;
        }
      } else {
        return;
      }
    }
  }

  /// Konumdaki anahtar sözcüğü tüketmeden okur (boş olabilir).
  String peekKeyword() {
    final start = pos;
    var end = start;
    while (end - start < 32 && pdfIsRegular(src.byteAt(end))) {
      end++;
    }
    return String.fromCharCodes(src.read(start, end - start));
  }

  String readKeyword() {
    final k = peekKeyword();
    pos += k.length;
    return k;
  }

  /// İşaretsiz tam sayı okur (xref ve nesne başlıkları için).
  int readUnsigned() {
    var c = _peek();
    if (!_isDigit(c)) _fail('Sayı bekleniyordu');
    var value = 0;
    var digits = 0;
    while (_isDigit(c)) {
      value = value * 10 + (c - 0x30);
      if (++digits > 18) _fail('Sayı çok büyük');
      pos++;
      c = _peek();
    }
    return value;
  }

  /// Bir PDF nesnesi ayrıştırır.
  Object parseObject([int depth = 0]) {
    if (depth > _maxDepth) _fail('Nesne çok derin iç içe');
    skipWhitespace();
    final c = _peek();
    switch (c) {
      case -1:
        _fail('Beklenmeyen dosya sonu');
      case 0x2F: // /
        return parseName();
      case 0x28: // (
        return parseLiteralString();
      case 0x3C: // <
        return _peek(1) == 0x3C ? parseDict(depth) : parseHexString();
      case 0x5B: // [
        return parseArray(depth);
      case 0x2B || 0x2D || 0x2E: // + - .
        return _parseNumberOrRef();
      default:
        if (_isDigit(c)) return _parseNumberOrRef();
        if (!pdfIsRegular(c)) _fail('Beklenmeyen karakter ${String.fromCharCode(c)}');
        final kw = readKeyword();
        switch (kw) {
          case 'true':
            return true;
          case 'false':
            return false;
          case 'null':
            return PdfNull.instance;
        }
        pos -= kw.length;
        _fail('Beklenmeyen anahtar sözcük "$kw"');
    }
  }

  PdfName parseName() {
    pos++; // '/'
    final bytes = <int>[];
    while (true) {
      final c = _peek();
      if (!pdfIsRegular(c)) break;
      if (c == 0x23) {
        final h1 = _hexValue(_peek(1));
        final h2 = _hexValue(_peek(2));
        if (h1 >= 0 && h2 >= 0) {
          bytes.add(h1 * 16 + h2);
          pos += 3;
          continue;
        }
      }
      bytes.add(c);
      pos++;
    }
    return PdfName(String.fromCharCodes(bytes));
  }

  PdfString parseLiteralString() {
    pos++; // '('
    final out = BytesBuilder(copy: false);
    final buf = <int>[];
    var nesting = 1;
    while (true) {
      final c = _peek();
      if (c < 0) _fail('Kapanmamış dize');
      pos++;
      if (c == 0x5C) {
        // ters eğik çizgi kaçışları
        final e = _peek();
        if (e < 0) _fail('Kapanmamış dize');
        pos++;
        switch (e) {
          case 0x6E:
            buf.add(0x0A); // \n
          case 0x72:
            buf.add(0x0D); // \r
          case 0x74:
            buf.add(0x09); // \t
          case 0x62:
            buf.add(0x08); // \b
          case 0x66:
            buf.add(0x0C); // \f
          case 0x0D:
            if (_peek() == 0x0A) pos++; // satır devamı (CRLF)
          case 0x0A:
            break; // satır devamı
          default:
            if (e >= 0x30 && e <= 0x37) {
              // \ddd sekizlik (1-3 hane)
              var v = e - 0x30;
              for (var k = 0; k < 2; k++) {
                final d = _peek();
                if (d < 0x30 || d > 0x37) break;
                v = v * 8 + (d - 0x30);
                pos++;
              }
              buf.add(v & 0xFF);
            } else {
              buf.add(e); // \( \) \\ ve tanımsızlar: karakterin kendisi
            }
        }
      } else if (c == 0x28) {
        nesting++;
        buf.add(c);
      } else if (c == 0x29) {
        if (--nesting == 0) break;
        buf.add(c);
      } else if (c == 0x0D) {
        // Kaçışsız satır sonu her zaman \n sayılır (CRLF dahil).
        if (_peek() == 0x0A) pos++;
        buf.add(0x0A);
      } else {
        buf.add(c);
      }
      if (buf.length >= 4096) {
        out.add(Uint8List.fromList(buf));
        buf.clear();
      }
    }
    out.add(Uint8List.fromList(buf));
    return PdfString(out.takeBytes());
  }

  PdfString parseHexString() {
    pos++; // '<'
    final bytes = <int>[];
    var high = -1;
    while (true) {
      final c = _peek();
      if (c < 0) _fail('Kapanmamış onaltılık dize');
      pos++;
      if (c == 0x3E) break;
      if (pdfIsWhite(c)) continue;
      final v = _hexValue(c);
      if (v < 0) _fail('Geçersiz onaltılık dize');
      if (high < 0) {
        high = v;
      } else {
        bytes.add(high * 16 + v);
        high = -1;
      }
    }
    if (high >= 0) bytes.add(high * 16); // tek hane: sona 0 eklenir
    return PdfString(Uint8List.fromList(bytes), hex: true);
  }

  List<Object> parseArray(int depth) {
    pos++; // '['
    final items = <Object>[];
    while (true) {
      skipWhitespace();
      final c = _peek();
      if (c < 0) _fail('Kapanmamış dizi');
      if (c == 0x5D) {
        pos++;
        return items;
      }
      items.add(parseObject(depth + 1));
    }
  }

  PdfDict parseDict(int depth) {
    pos += 2; // '<<'
    final dict = PdfDict();
    while (true) {
      skipWhitespace();
      final c = _peek();
      if (c < 0) _fail('Kapanmamış sözlük');
      if (c == 0x3E) {
        if (_peek(1) != 0x3E) _fail('Sözlük sonu ">>" bekleniyordu');
        pos += 2;
        return dict;
      }
      if (c != 0x2F) _fail('Sözlük anahtarı bekleniyordu');
      final key = parseName().value;
      skipWhitespace();
      // Değeri eksik anahtar (ör. "/A >>"): yok sayılır.
      if (_peek() == 0x3E && _peek(1) == 0x3E) continue;
      final value = parseObject(depth + 1);
      // null değerli anahtar, anahtarın olmamasıyla eşdeğerdir.
      if (value is PdfNull) {
        dict.remove(key);
      } else {
        dict[key] = value;
      }
    }
  }

  Object _parseNumberOrRef() {
    final start = pos;
    var negative = false;
    var c = _peek();
    // Birden çok işaret (ör. "--5") hoşgörüyle okunur.
    while (c == 0x2B || c == 0x2D) {
      if (c == 0x2D) negative = !negative;
      pos++;
      c = _peek();
    }
    final intStart = pos;
    while (_isDigit(_peek())) {
      pos++;
    }
    final intDigits = pos - intStart;
    var fracDigits = 0;
    var hasDot = false;
    if (_peek() == 0x2E) {
      hasDot = true;
      pos++;
      final fracStart = pos;
      while (_isDigit(_peek())) {
        pos++;
      }
      fracDigits = pos - fracStart;
    }
    if (intDigits == 0 && fracDigits == 0) return 0; // "-" ya da "." tek başına: 0
    final text = String.fromCharCodes(src.read(intStart, pos - intStart));
    if (hasDot) {
      final v = double.parse(text.startsWith('.') ? '0$text' : (text.endsWith('.') ? '${text}0' : text));
      return negative ? -v : v;
    }
    final parsed = int.tryParse(text);
    if (parsed == null) {
      final v = double.parse(text);
      return negative ? -v : v;
    }
    if (negative || start != intStart) return negative ? -parsed : parsed;

    // "N G R" başvurusu mu?
    final save = pos;
    skipWhitespace();
    if (_isDigit(_peek()) && pos > save) {
      var gen = 0;
      var digits = 0;
      while (_isDigit(_peek())) {
        gen = gen * 10 + (_peek() - 0x30);
        pos++;
        digits++;
      }
      final after = _peek();
      if (digits <= 6 && (after < 0 || pdfIsWhite(after) || pdfIsDelimiter(after))) {
        final beforeWs = pos;
        skipWhitespace();
        if (_peek() == 0x52 && pos > beforeWs) {
          final next = _peek(1);
          if (next < 0 || pdfIsWhite(next) || pdfIsDelimiter(next)) {
            pos++;
            return PdfRef(parsed, gen);
          }
        }
      }
    }
    pos = save;
    return parsed;
  }

  /// `N G obj` başlığını okur.
  (int num, int gen) parseObjectHeader() {
    skipWhitespace();
    final num = readUnsigned();
    final ws1 = pos;
    skipWhitespace();
    if (pos == ws1) _fail('Nesne başlığı bozuk');
    final gen = readUnsigned();
    skipWhitespace();
    if (readKeyword() != 'obj') _fail('"obj" bekleniyordu');
    return (num, gen);
  }

  /// [pos]'taki dolaylı nesneyi ayrıştırır.
  ///
  /// [resolveLength], dolaylı `/Length` değerini çözer (`null` = çözülemedi →
  /// `endstream` aranır).
  ParsedIndirect parseIndirect({int? Function(Object lengthValue)? resolveLength}) {
    final (num, gen) = parseObjectHeader();
    final value = parseObject();
    final afterValue = pos;
    skipWhitespace();
    if (value is PdfDict && peekKeyword() == 'stream') {
      pos += 6;
      // "stream" sonrası satır sonu: CRLF ya da LF (hoşgörü: yalnız CR, boşluklar).
      while (_peek() == 0x20) {
        pos++;
      }
      if (_peek() == 0x0D) {
        pos++;
        if (_peek() == 0x0A) pos++;
      } else if (_peek() == 0x0A) {
        pos++;
      }
      final dataStart = pos;
      final length = _streamLength(value, dataStart, resolveLength);
      pos = dataStart + length;
      skipWhitespace();
      if (peekKeyword() == 'endstream') pos += 9;
      final stream = PdfStream(value, offset: dataStart, length: length);
      return ParsedIndirect(num, gen, stream, _skipEndobj());
    }
    pos = afterValue;
    return ParsedIndirect(num, gen, value, _skipEndobj());
  }

  int _skipEndobj() {
    final save = pos;
    skipWhitespace();
    if (peekKeyword() == 'endobj') {
      pos += 6;
      return pos;
    }
    pos = save;
    return pos;
  }

  /// Akış uzunluğu: /Length doğrulanır; tutmazsa `endstream` aranır.
  int _streamLength(PdfDict dict, int dataStart, int? Function(Object lengthValue)? resolveLength) {
    final raw = dict['Length'];
    int? length;
    if (raw is int) {
      length = raw;
    } else if (raw != null && resolveLength != null) {
      try {
        length = resolveLength(raw);
      } on PdfFormatException {
        length = null;
      }
    }
    if (length != null && length >= 0 && dataStart + length <= src.length && _endstreamAt(dataStart + length)) {
      return length;
    }
    // Uzunluk yanlış / yok: ilk "endstream"i ara.
    final found = src.indexOf(_endstream, dataStart);
    if (found < 0) _fail('Akış sonu (endstream) bulunamadı');
    var end = found;
    if (end > dataStart && src.byteAt(end - 1) == 0x0A) {
      end--;
      if (end > dataStart && src.byteAt(end - 1) == 0x0D) end--;
    } else if (end > dataStart && src.byteAt(end - 1) == 0x0D) {
      end--;
    }
    return end - dataStart;
  }

  bool _endstreamAt(int at) {
    var p = at;
    while (pdfIsWhite(src.byteAt(p)) && p - at < 4) {
      p++;
    }
    for (var k = 0; k < _endstream.length; k++) {
      if (src.byteAt(p + k) != _endstream[k]) return false;
    }
    return true;
  }
}
