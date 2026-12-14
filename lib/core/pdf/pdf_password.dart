import 'dart:convert';

/// AES-256 (PDF 2.0, R6) şifresinin en fazla UTF-8 bayt uzunluğu (ISO 32000-2, 7.6.4.3.3).
const kMaxPdfPasswordBytes = 127;

/// Şifreyi PDF 2.0'ın beklediği biçime getirir: SASLprep'in (RFC 4013) temel eşlemeleri
/// ve 127 baytlık sınır. Acrobat da girilen şifreye aynı işlemi uygular; böylece kaydedilen
/// dosya her okuyucuda aynı şifreyle açılır.
///
/// - ASCII olmayan boşluklar (ör. bölünmez boşluk U+00A0) → normal boşluk
/// - "hiçbir şeye eşlenen" görünmez karakterler (yumuşak tire, sıfır genişlikli birleştirici…) silinir
/// - UTF-8 karşılığı 127 baytı aşarsa karakter bölünmeden kesilir
///
/// Not: Dart'ta Unicode NFKC olmadığı için uyumluluk ayrıştırması yapılmaz (Türkçe
/// karakterler zaten birleşik biçimde yazılır; etkilenmez).
String normalizePdfPassword(String password) {
  final buffer = StringBuffer();
  var bytes = 0;
  for (final rune in password.runes) {
    if (_mappedToNothing(rune)) continue;
    final mapped = _isNonAsciiSpace(rune) ? 0x20 : rune;
    final size = _utf8Length(mapped);
    if (bytes + size > kMaxPdfPasswordBytes) break;
    bytes += size;
    buffer.writeCharCode(mapped);
  }
  return buffer.toString();
}

/// Şifre, normalize edildiğinde 127 bayta sığıyor mu? (Kesilmeden tamamı kullanılır mı?)
bool fitsPdfPasswordLimit(String password) {
  final cleaned = String.fromCharCodes(
    password.runes.where((r) => !_mappedToNothing(r)).map((r) => _isNonAsciiSpace(r) ? 0x20 : r),
  );
  return utf8.encode(cleaned).length <= kMaxPdfPasswordBytes;
}

int _utf8Length(int rune) => rune < 0x80 ? 1 : (rune < 0x800 ? 2 : (rune < 0x10000 ? 3 : 4));

/// RFC 3454 C.1.2: ASCII olmayan boşluk karakterleri.
bool _isNonAsciiSpace(int r) =>
    r == 0x00A0 ||
    r == 0x1680 ||
    (r >= 0x2000 && r <= 0x200B) ||
    r == 0x202F ||
    r == 0x205F ||
    r == 0x3000;

/// RFC 3454 B.1: hiçbir şeye eşlenen karakterler.
bool _mappedToNothing(int r) =>
    r == 0x00AD ||
    r == 0x034F ||
    r == 0x1806 ||
    (r >= 0x180B && r <= 0x180D) ||
    r == 0x200C ||
    r == 0x200D ||
    r == 0x2060 ||
    (r >= 0xFE00 && r <= 0xFE0F) ||
    r == 0xFEFF;
