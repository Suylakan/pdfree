import 'dart:typed_data';

import 'pdf_content_scan.dart';
import 'pdf_objects.dart';

/// İçerik akışındaki bir operatör, işlenenleri ve akıştaki yeri.
class ContentOp {
  ContentOp(this.name, this.args, this.start, this.argsEnd, this.end);

  final String name;

  /// Sayı (`double`), [PdfName], [PdfString], `List<Object>` ya da [PdfDict].
  final List<Object> args;

  /// İlk işlenenin (yoksa operatörün) başlangıcı.
  final int start;

  /// Operatör adının başlangıcı ve sonu.
  final int argsEnd;
  final int end;

  double number(int i) {
    final v = i >= 0 && i < args.length ? args[i] : null;
    return v is double ? v : 0;
  }
}

/// [data] (çözülmüş) içerik akışını operatör operatör okur; her birini [onOp]'a verir.
/// Satır içi resimler (BI … EI) tek `BI` operatörü sayılır. Sözdizimi anlaşılamazsa
/// [ContentScanException].
void readContentOps(Uint8List data, void Function(ContentOp op) onOp) => _OpReader(data).run(onOp);

class _OpReader {
  _OpReader(this.b);

  final Uint8List b;
  int p = 0;

  void run(void Function(ContentOp op) onOp) {
    var args = <Object>[];
    var start = -1;
    while (true) {
      _skipSpace();
      if (p >= b.length) return;
      final at = p;
      final c = b[p];
      if (_isOperand(c)) {
        if (start < 0) start = at;
        args.add(_value(0));
        continue;
      }
      final word = _regular();
      if (word.isEmpty) throw ContentScanException('Beklenmeyen karakter ${String.fromCharCode(c)} @$p');
      final literal = _literal(word);
      if (literal != null) {
        if (start < 0) start = at;
        args.add(literal);
        continue;
      }
      if (word == 'BI') _skipInlineImage();
      onOp(ContentOp(word, args, start < 0 ? at : start, at, p));
      args = <Object>[];
      start = -1;
    }
  }

  static bool _isOperand(int c) => c == 0x2F || c == 0x28 || c == 0x3C || c == 0x5B;

  /// Sayı / true / false / null; operatörse `null`.
  static Object? _literal(String word) {
    final first = word.codeUnitAt(0);
    if ((first >= 0x30 && first <= 0x39) || first == 0x2B || first == 0x2D || first == 0x2E) {
      return double.tryParse(word) ?? _looseNumber(word);
    }
    return switch (word) {
      'true' => true,
      'false' => false,
      'null' => PdfNull.instance,
      _ => null,
    };
  }

  /// Bozuk ama yaygın sayılar ("--5", "1.2.3", "5-3"): anlaşılan baş kısmı alınır.
  static double _looseNumber(String word) {
    final match = RegExp(r'^[+-]*(\d*\.?\d*)').firstMatch(word);
    final value = double.tryParse(match?.group(1) ?? '') ?? 0;
    return word.startsWith('-') ? -value : value;
  }

  Object _value(int depth) {
    if (depth > 32) throw const ContentScanException('Çok derin iç içe değer');
    final c = b[p];
    if (c == 0x2F) return PdfName(_name());
    if (c == 0x28) return _literalString();
    if (c == 0x5B) {
      p++;
      final list = <Object>[];
      while (true) {
        _skipSpace();
        if (p >= b.length) throw const ContentScanException('Dizi kapanmadı');
        if (b[p] == 0x5D) {
          p++;
          return list;
        }
        list.add(_element(depth));
      }
    }
    if (p + 1 < b.length && b[p + 1] == 0x3C) {
      p += 2;
      final dict = PdfDict();
      while (true) {
        _skipSpace();
        if (p + 1 >= b.length) throw const ContentScanException('Sözlük kapanmadı');
        if (b[p] == 0x3E && b[p + 1] == 0x3E) {
          p += 2;
          return dict;
        }
        if (b[p] != 0x2F) throw ContentScanException('Sözlükte ad beklenirken @$p');
        final key = _name();
        _skipSpace();
        if (p >= b.length) throw const ContentScanException('Sözlük kapanmadı');
        dict[key] = _element(depth);
      }
    }
    return _hexString();
  }

  Object _element(int depth) {
    if (_isOperand(b[p])) return _value(depth + 1);
    final at = p;
    final word = _regular();
    if (word.isEmpty) throw ContentScanException('Beklenmeyen karakter @$at');
    // Dizideki yabancı sözcük yok sayılmaz: konumu bilinsin diye ad olarak tutulur.
    return _literal(word) ?? PdfName(word);
  }

  /// `BI`'dan sonra: sözlük, `ID`, ikili veri, `EI`.
  void _skipInlineImage() {
    while (true) {
      _skipSpace();
      if (p >= b.length) throw const ContentScanException('Satır içi resim bitmedi');
      if (_isOperand(b[p])) {
        _value(0);
        continue;
      }
      final word = _regular();
      if (word == 'ID') break;
      if (word.isEmpty) throw ContentScanException('Satır içi resimde beklenmeyen bayt @$p');
    }
    p++; // ID'den sonraki tek boşluk
    while (p + 1 < b.length) {
      if (b[p] == 0x45 && b[p + 1] == 0x49 && _isSpace(b[p - 1]) && (p + 2 >= b.length || !_isRegular(b[p + 2]))) {
        p += 2;
        return;
      }
      p++;
    }
    throw const ContentScanException('Satır içi resmin sonu (EI) bulunamadı');
  }

  // ------------------------------------------------------------------ Belirteçler

  void _skipSpace() {
    while (p < b.length) {
      final c = b[p];
      if (_isSpace(c)) {
        p++;
      } else if (c == 0x25) {
        while (p < b.length && b[p] != 0x0A && b[p] != 0x0D) {
          p++;
        }
      } else {
        return;
      }
    }
  }

  String _regular() {
    final start = p;
    while (p < b.length && _isRegular(b[p])) {
      p++;
    }
    return String.fromCharCodes(b, start, p);
  }

  String _name() {
    p++;
    final raw = _regular();
    if (!raw.contains('#')) return raw;
    return raw.replaceAllMapped(
      RegExp('#([0-9A-Fa-f]{2})'),
      (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
    );
  }

  PdfString _literalString() {
    p++;
    final out = BytesBuilder(copy: false);
    var depth = 1;
    while (p < b.length) {
      var c = b[p++];
      if (c == 0x5C) {
        if (p >= b.length) break;
        c = b[p++];
        switch (c) {
          case 0x6E:
            out.addByte(0x0A);
          case 0x72:
            out.addByte(0x0D);
          case 0x74:
            out.addByte(0x09);
          case 0x62:
            out.addByte(0x08);
          case 0x66:
            out.addByte(0x0C);
          case 0x0D: // satır devamı
            if (p < b.length && b[p] == 0x0A) p++;
          case 0x0A:
            break;
          case >= 0x30 && <= 0x37:
            var v = c - 0x30;
            for (var i = 0; i < 2 && p < b.length && b[p] >= 0x30 && b[p] <= 0x37; i++) {
              v = v * 8 + b[p++] - 0x30;
            }
            out.addByte(v & 0xFF);
          default:
            out.addByte(c);
        }
      } else if (c == 0x28) {
        depth++;
        out.addByte(c);
      } else if (c == 0x29) {
        if (--depth == 0) return PdfString(out.takeBytes());
        out.addByte(c);
      } else if (c == 0x0D) {
        // Kaçışsız satır sonu tek LF sayılır.
        if (p < b.length && b[p] == 0x0A) p++;
        out.addByte(0x0A);
      } else {
        out.addByte(c);
      }
    }
    throw const ContentScanException('Dize kapanmadı');
  }

  PdfString _hexString() {
    p++;
    final out = BytesBuilder(copy: false);
    var high = -1;
    while (p < b.length && b[p] != 0x3E) {
      final v = _hex(b[p++]);
      if (v < 0) continue;
      if (high < 0) {
        high = v;
      } else {
        out.addByte(high << 4 | v);
        high = -1;
      }
    }
    if (p >= b.length) throw const ContentScanException('Onaltılık dize kapanmadı');
    p++;
    if (high >= 0) out.addByte(high << 4);
    return PdfString(out.takeBytes(), hex: true);
  }

  static int _hex(int c) {
    if (c >= 0x30 && c <= 0x39) return c - 0x30;
    if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
    if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
    return -1;
  }

  static bool _isSpace(int c) => c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C || c == 0x00;

  static bool _isRegular(int c) =>
      !_isSpace(c) &&
      c != 0x28 &&
      c != 0x29 &&
      c != 0x3C &&
      c != 0x3E &&
      c != 0x5B &&
      c != 0x5D &&
      c != 0x7B &&
      c != 0x7D &&
      c != 0x2F &&
      c != 0x25;
}
