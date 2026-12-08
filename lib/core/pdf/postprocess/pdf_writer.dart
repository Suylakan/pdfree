import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'pdf_gc.dart';
import 'pdf_objects.dart';

/// Kanonik PDF değer yazıcı.
///
/// [refAction] ölü başvuruların nasıl yazılacağını belirler (dizide çıkar / `null`,
/// sözlükte anahtarı sil). [encryptString] verilirse tüm dizeler şifrelenip
/// onaltılık yazılır. [genOf] başvurularda hedefin gerçek kuşak numarasını verir.
class PdfSerializer {
  PdfSerializer({this.refAction, this.encryptString, this.genOf});

  final RefAction Function(PdfRef ref)? refAction;
  final Uint8List Function(Uint8List plain)? encryptString;
  final int Function(int num)? genOf;

  /// Tek bir değeri bayt dizisine yazar.
  Uint8List serialize(Object value) {
    final out = BytesBuilder(copy: false);
    write(out, value);
    return out.takeBytes();
  }

  void write(BytesBuilder out, Object value) {
    if (value is PdfRef) {
      final action = refAction?.call(value) ?? RefAction.keep;
      if (action == RefAction.keep) {
        _ascii(out, '${value.num} ${genOf?.call(value.num) ?? value.gen} R');
      } else {
        _ascii(out, 'null');
      }
    } else if (value is PdfName) {
      writeName(out, value.value);
    } else if (value is PdfString) {
      _writeString(out, value);
    } else if (value is int) {
      _ascii(out, value.toString());
    } else if (value is double) {
      _ascii(out, formatReal(value));
    } else if (value is bool) {
      _ascii(out, value ? 'true' : 'false');
    } else if (value is PdfNull) {
      _ascii(out, 'null');
    } else if (value is List) {
      out.addByte(0x5B);
      var first = true;
      for (final item in value) {
        if (item is PdfRef && refAction != null) {
          final action = refAction!(item);
          if (action == RefAction.remove) continue;
          if (!first) out.addByte(0x20);
          first = false;
          if (action == RefAction.nullify) {
            _ascii(out, 'null');
            continue;
          }
        } else {
          if (!first) out.addByte(0x20);
          first = false;
        }
        write(out, item as Object);
      }
      out.addByte(0x5D);
    } else if (value is PdfDict) {
      writeDict(out, value);
    } else {
      throw PdfFormatException('Yazılamayan değer türü: ${value.runtimeType}');
    }
  }

  void writeDict(BytesBuilder out, PdfDict dict) {
    out
      ..addByte(0x3C)
      ..addByte(0x3C);
    var first = true;
    dict.entries.forEach((key, value) {
      if (value is PdfRef && refAction != null && refAction!(value) != RefAction.keep) return;
      if (value is PdfNull) return;
      if (!first) out.addByte(0x20);
      first = false;
      writeName(out, key);
      out.addByte(0x20);
      write(out, value);
    });
    out
      ..addByte(0x3E)
      ..addByte(0x3E);
  }

  void _writeString(BytesBuilder out, PdfString s) {
    final enc = encryptString;
    if (enc != null) {
      _writeHex(out, enc(s.bytes));
      return;
    }
    if (s.hex || !_isPrintable(s.bytes)) {
      _writeHex(out, s.bytes);
      return;
    }
    out.addByte(0x28);
    for (final b in s.bytes) {
      switch (b) {
        case 0x28 || 0x29 || 0x5C: // ( ) \
          out
            ..addByte(0x5C)
            ..addByte(b);
        case 0x0A:
          _ascii(out, r'\n');
        case 0x0D:
          _ascii(out, r'\r');
        case 0x09:
          _ascii(out, r'\t');
        case 0x08:
          _ascii(out, r'\b');
        case 0x0C:
          _ascii(out, r'\f');
        default:
          out.addByte(b);
      }
    }
    out.addByte(0x29);
  }

  static bool _isPrintable(Uint8List bytes) {
    for (final b in bytes) {
      if (b >= 0x20 && b < 0x7F) continue;
      if (b == 0x0A || b == 0x0D || b == 0x09 || b == 0x08 || b == 0x0C) continue;
      return false;
    }
    return true;
  }

  static const _hexDigits = '0123456789ABCDEF';

  static void _writeHex(BytesBuilder out, Uint8List bytes) {
    final buf = Uint8List(bytes.length * 2 + 2);
    buf[0] = 0x3C;
    for (var i = 0; i < bytes.length; i++) {
      buf[1 + i * 2] = _hexDigits.codeUnitAt(bytes[i] >> 4);
      buf[2 + i * 2] = _hexDigits.codeUnitAt(bytes[i] & 0xF);
    }
    buf[buf.length - 1] = 0x3E;
    out.add(buf);
  }

  /// Ad yazımı: sınırlayıcılar, boşluklar, `#` ve yazdırılamayanlar #xx olur.
  static void writeName(BytesBuilder out, String name) {
    out.addByte(0x2F);
    for (final unit in name.codeUnits) {
      // Ad baytları latin1 olarak saklanır; 255 üstü (olmamalı) UTF-8 yazılır.
      final bytes = unit < 256 ? [unit] : utf8.encode(String.fromCharCode(unit));
      for (final b in bytes) {
        final needsEscape = b < 0x21 ||
            b > 0x7E ||
            b == 0x23 || // #
            b == 0x28 ||
            b == 0x29 ||
            b == 0x3C ||
            b == 0x3E ||
            b == 0x5B ||
            b == 0x5D ||
            b == 0x7B ||
            b == 0x7D ||
            b == 0x2F ||
            b == 0x25;
        if (needsEscape) {
          out
            ..addByte(0x23)
            ..addByte(_hexDigits.codeUnitAt((b >> 4) & 0xF))
            ..addByte(_hexDigits.codeUnitAt(b & 0xF));
        } else {
          out.addByte(b);
        }
      }
    }
  }

  /// Üssüz, sondaki sıfırları kırpılmış gerçel sayı.
  static String formatReal(double v) {
    if (!v.isFinite) return '0';
    if (v == v.roundToDouble() && v.abs() < 1e15) {
      final i = v.toInt();
      return i == 0 ? '0' : i.toString();
    }
    var s = v.abs() >= 1e20 ? v.toStringAsFixed(0) : v.toStringAsFixed(10);
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'0+$'), '');
      if (s.endsWith('.')) s = s.substring(0, s.length - 1);
    }
    if (s == '-0' || s.isEmpty) return '0';
    return s;
  }

  static void _ascii(BytesBuilder out, String s) => out.add(s.codeUnits);
}

/// Çıktı dosyasına arabellekli, akışlı yazıcı (tüm dosya bellekte tutulmaz).
class PdfOutputSink {
  PdfOutputSink(String path) : _raf = File(path).openSync(mode: FileMode.write);

  static const int _flushAt = 256 * 1024;

  final RandomAccessFile _raf;
  final BytesBuilder _buffer = BytesBuilder(copy: true);
  int _position = 0;

  /// Şimdiye kadar yazılan bayt sayısı (xref ofsetleri için).
  int get position => _position;

  void add(List<int> bytes) {
    if (bytes.isEmpty) return;
    _position += bytes.length;
    if (bytes.length >= _flushAt) {
      _flush();
      _raf.writeFromSync(bytes);
      return;
    }
    _buffer.add(bytes);
    if (_buffer.length >= _flushAt) _flush();
  }

  void ascii(String s) => add(s.codeUnits);

  void _flush() {
    if (_buffer.isEmpty) return;
    _raf.writeFromSync(_buffer.takeBytes());
  }

  void close() {
    _flush();
    _raf
      ..flushSync()
      ..closeSync();
  }

  /// Hata sonrası: dosyayı boşaltıp kapatır (yarım PDF bırakılmaz).
  void abort() {
    try {
      _buffer.clear();
      _raf
        ..truncateSync(0)
        ..closeSync();
    } on FileSystemException {
      // kapatılamadıysa yapılacak bir şey yok
    }
  }
}
