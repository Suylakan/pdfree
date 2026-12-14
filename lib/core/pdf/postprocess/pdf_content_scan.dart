import 'dart:typed_data';

/// İçerik akışındaki kaynak adı kullanımları (kategori → adlar).
///
/// Kategoriler /Resources sözlüğündeki alt sözlük adlarıdır: XObject, Font, ExtGState,
/// Shading, Pattern, ColorSpace, Properties.
class ContentUsage {
  final Map<String, Set<String>> names = {};

  void add(String category, String name) => (names[category] ??= {}).add(name);

  Set<String> of(String category) => names[category] ?? const {};
}

/// İçerik akışı çözümlenemedi (bilinmeyen sözdizimi): kaynaklar budanmamalı.
class ContentScanException implements Exception {
  const ContentScanException(this.message);

  final String message;

  @override
  String toString() => 'ContentScanException: $message';
}

/// Cihaz renk uzayları ve özel adlar kaynak sözlüğünde aranmaz.
const _builtinColorSpaces = {
  'DeviceGray', 'DeviceRGB', 'DeviceCMYK', 'Pattern', //
  'G', 'RGB', 'CMYK', 'I', 'Indexed', // satır içi resim kısaltmaları
};

/// [data] (çözülmüş) içerik akışını tarar ve kullanılan kaynak adlarını [usage]'a ekler.
///
/// Yalnızca adları toplar; çizim yapmaz. Sözdizimi anlaşılamazsa [ContentScanException]
/// fırlatır (çağıran bu durumda o kaynak sözlüğünü budamaz — güvenli taraf).
void scanContentStream(Uint8List data, ContentUsage usage) => _ContentScanner(data, usage).run();

class _ContentScanner {
  _ContentScanner(this.b, this.usage);

  final Uint8List b;
  final ContentUsage usage;
  int p = 0;

  /// Son operatörden bu yana görülen işlenenler (ad ise metni, değilse `null`).
  final List<String?> operands = [];

  void run() {
    while (true) {
      _skipSpace();
      if (p >= b.length) return;
      final c = b[p];
      if (c == 0x2F) {
        operands.add(_name());
      } else if (c == 0x28) {
        _literalString();
        operands.add(null);
      } else if (c == 0x3C) {
        if (p + 1 < b.length && b[p + 1] == 0x3C) {
          _skipNested(); // satır içi sözlük (ör. BDC özellikleri)
        } else {
          _hexString();
        }
        operands.add(null);
      } else if (c == 0x5B) {
        _skipNested(); // dizi (ör. TJ, d)
        operands.add(null);
      } else if (c == 0x5D || c == 0x3E || c == 0x29 || c == 0x7B || c == 0x7D) {
        // Eşleşmeyen kapanış ya da PostScript süslü parantezi: anlamıyoruz.
        throw ContentScanException('Beklenmeyen karakter ${String.fromCharCode(c)} @$p');
      } else {
        final word = _regular();
        if (word.isEmpty) throw ContentScanException('Boş belirteç @$p');
        if (_isNumber(word) || word == 'true' || word == 'false' || word == 'null') {
          operands.add(null);
        } else {
          _operator(word);
          operands.clear();
        }
      }
    }
  }

  String? _lastName() => operands.isEmpty ? null : operands.last;

  void _operator(String op) {
    switch (op) {
      case 'Do':
        _use('XObject', _lastName());
      case 'Tf':
        _use('Font', operands.length >= 2 ? operands[operands.length - 2] : null);
      case 'gs':
        _use('ExtGState', _lastName());
      case 'sh':
        _use('Shading', _lastName());
      case 'cs' || 'CS':
        final name = _lastName();
        if (name != null && !_builtinColorSpaces.contains(name)) usage.add('ColorSpace', name);
      case 'scn' || 'SCN':
        _use('Pattern', _lastName());
      case 'BDC' || 'DP':
        // /Etiket /özellikAdı BDC  (satır içi sözlükte ad yoktur)
        if (operands.length >= 2) _use('Properties', operands[operands.length - 1]);
      case 'BI':
        _inlineImage();
    }
  }

  void _use(String category, String? name) {
    if (name != null) usage.add(category, name);
  }

  /// BI … ID (ikili veri) EI. Renk uzayı adı kaynağa başvurabilir (/CS /CS0).
  void _inlineImage() {
    String? lastKey;
    while (true) {
      _skipSpace();
      if (p >= b.length) throw const ContentScanException('Satır içi resim bitmedi');
      final c = b[p];
      if (c == 0x2F) {
        final name = _name();
        if (lastKey == null) {
          lastKey = name;
        } else {
          if ((lastKey == 'CS' || lastKey == 'ColorSpace') && !_builtinColorSpaces.contains(name)) {
            usage.add('ColorSpace', name);
          }
          lastKey = null;
        }
        continue;
      }
      if (c == 0x5B || (c == 0x3C && p + 1 < b.length && b[p + 1] == 0x3C)) {
        _skipNested();
      } else if (c == 0x28) {
        _literalString();
      } else if (c == 0x3C) {
        _hexString();
      } else {
        final word = _regular();
        if (word == 'ID') break;
        if (word.isEmpty) throw ContentScanException('Satır içi resimde beklenmeyen bayt @$p');
      }
      lastKey = null;
    }
    // ID'den sonra tek boşluk, sonra ikili veri; "EI" boşluklar arasında aranır.
    p++;
    while (p + 1 < b.length) {
      if (b[p] == 0x45 && b[p + 1] == 0x49 && _isSpace(b[p - 1]) && (p + 2 >= b.length || _isSpaceOrDelim(b[p + 2]))) {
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

  String _name() {
    p++; // '/'
    final out = StringBuffer();
    while (p < b.length && !_isSpaceOrDelim(b[p])) {
      final c = b[p];
      if (c == 0x23 && p + 2 < b.length) {
        final v = int.tryParse(String.fromCharCodes(b, p + 1, p + 3), radix: 16);
        if (v != null) {
          out.writeCharCode(v);
          p += 3;
          continue;
        }
      }
      out.writeCharCode(c);
      p++;
    }
    return out.toString();
  }

  String _regular() {
    final start = p;
    while (p < b.length && !_isSpaceOrDelim(b[p])) {
      p++;
    }
    return String.fromCharCodes(b, start, p);
  }

  void _literalString() {
    p++; // '('
    var depth = 1;
    while (p < b.length) {
      final c = b[p++];
      if (c == 0x5C) {
        p++; // kaçış: sonraki bayt
      } else if (c == 0x28) {
        depth++;
      } else if (c == 0x29) {
        depth--;
        if (depth == 0) return;
      }
    }
    throw const ContentScanException('Dize kapanmadı');
  }

  void _hexString() {
    p++; // '<'
    while (p < b.length && b[p] != 0x3E) {
      p++;
    }
    if (p >= b.length) throw const ContentScanException('Onaltılık dize kapanmadı');
    p++;
  }

  /// [ … ] ya da << … >> bloğunu (iç içe, dizeler dahil) atlar.
  void _skipNested() {
    var depth = 0;
    while (p < b.length) {
      final c = b[p];
      if (c == 0x28) {
        _literalString();
        continue;
      }
      if (c == 0x25) {
        _skipSpace();
        continue;
      }
      if (c == 0x5B) {
        depth++;
        p++;
      } else if (c == 0x5D) {
        depth--;
        p++;
      } else if (c == 0x3C && p + 1 < b.length && b[p + 1] == 0x3C) {
        depth++;
        p += 2;
      } else if (c == 0x3E && p + 1 < b.length && b[p + 1] == 0x3E) {
        depth--;
        p += 2;
      } else if (c == 0x3C) {
        _hexString();
      } else {
        p++;
      }
      if (depth == 0) return;
      if (depth < 0) throw ContentScanException('Eşleşmeyen kapanış @$p');
    }
    throw const ContentScanException('Dizi / sözlük kapanmadı');
  }

  static bool _isNumber(String w) {
    final first = w.codeUnitAt(0);
    return (first >= 0x30 && first <= 0x39) || first == 0x2B || first == 0x2D || first == 0x2E;
  }

  static bool _isSpace(int c) => c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C || c == 0x00;

  static bool _isSpaceOrDelim(int c) =>
      _isSpace(c) ||
      c == 0x28 ||
      c == 0x29 ||
      c == 0x3C ||
      c == 0x3E ||
      c == 0x5B ||
      c == 0x5D ||
      c == 0x7B ||
      c == 0x7D ||
      c == 0x2F ||
      c == 0x25;
}
