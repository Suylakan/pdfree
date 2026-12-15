import 'dart:typed_data';

/// Gömdüğümüz Unicode fontun PDF'teki adı (BaseFont). Belgede aynı adlı başka bir font
/// (ör. "NotoSans-Regular" adlı bir ALT KÜME) varsa PDFium içerik üretirken fontları
/// ada göre eşleyip yanlış fontu kullanıyor; benzersiz ad bunu önler.
const kEmbeddedFontName = 'NotoSansPDFree-R';

/// TrueType / OpenType fontun PostScript adını (name tablosu, nameID 6) yerinde
/// değiştirir. Uzunluk korunur: [newName] kayıt uzunluğuna kesilir / '-' ile doldurulur
/// (tablo kaymaz). Yalnızca ASCII ad. Font tanınmazsa bayt dizisi aynen döner.
Uint8List renamePostScriptName(Uint8List font, String newName) {
  if (font.length < 12) return font;
  final out = Uint8List.fromList(font);
  final data = ByteData.sublistView(out);
  final numTables = data.getUint16(4);
  if (12 + numTables * 16 > out.length) return font;
  for (var t = 0; t < numTables; t++) {
    final record = 12 + t * 16;
    final tag = String.fromCharCodes(out.sublist(record, record + 4));
    if (tag != 'name') continue;
    final table = data.getUint32(record + 8);
    final tableLength = data.getUint32(record + 12);
    if (table + 6 > out.length || table + tableLength > out.length) return font;
    final count = data.getUint16(table + 2);
    final storage = table + data.getUint16(table + 4);
    for (var i = 0; i < count; i++) {
      final r = table + 6 + i * 12;
      if (r + 12 > table + tableLength) break;
      final platform = data.getUint16(r);
      final nameId = data.getUint16(r + 6);
      final length = data.getUint16(r + 8);
      final offset = storage + data.getUint16(r + 10);
      if (nameId != 6 || offset + length > out.length) continue;
      final utf16 = platform == 0 || platform == 3;
      final chars = utf16 ? length ~/ 2 : length;
      final name = newName.length >= chars ? newName.substring(0, chars) : newName.padRight(chars, '-');
      for (var c = 0; c < chars; c++) {
        final unit = name.codeUnitAt(c) & 0x7F;
        if (utf16) {
          out[offset + c * 2] = 0;
          out[offset + c * 2 + 1] = unit;
        } else {
          out[offset + c] = unit;
        }
      }
    }
    return out;
  }
  return font;
}
