import 'dart:typed_data';

/// JPEG'den kişisel üst verileri KAYIPSIZ atar (resim verisine dokunmadan).
///
/// Telefon fotoğrafları EXIF'te konum (GPS), cihaz seri numarası, çekim zamanı ve küçük
/// önizleme taşır; JPEG PDF'e olduğu gibi gömülünce bunlar paylaşılan dosyaya sızar.
///
/// Atılanlar: APP1 (Exif / XMP), APP2'nin ICC olmayanları (MPF ek resimleri), APP3–APP13,
/// APP15, yorumlar (COM) ve dosya sonundan (EOI) sonra gelen her şey (ek resimler, kazanç
/// haritaları). Kalanlar: JFIF (APP0), ICC renk profili (APP2 "ICC_PROFILE"), Adobe (APP14)
/// ve resmi çözmek için gereken tüm bölümler.
///
/// JPEG değilse ya da yapı anlaşılamazsa veri OLDUĞU GİBİ döner (asla bozulmaz).
Uint8List stripJpegMetadata(Uint8List b) {
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return b;
  final out = BytesBuilder(copy: false)..add(Uint8List.sublistView(b, 0, 2));
  var p = 2;
  while (p + 4 <= b.length) {
    if (b[p] != 0xFF) return b; // beklenmeyen yapı: dokunma
    final marker = b[p + 1];
    if (marker == 0xFF) {
      p++; // dolgu baytı
      continue;
    }
    if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      out.add(Uint8List.sublistView(b, p, p + 2));
      p += 2;
      continue;
    }
    if (marker == 0xD9) {
      out.add(Uint8List.sublistView(b, p, p + 2));
      return out.takeBytes();
    }
    final len = (b[p + 2] << 8) | b[p + 3];
    final end = p + 2 + len;
    if (len < 2 || end > b.length) return b;
    if (marker == 0xDA) {
      // SOS: sıkıştırılmış veri ilk EOI'ye (FFD9) kadar sürer; sonrası (ek resimler) atılır.
      var q = end;
      while (q + 1 < b.length && !(b[q] == 0xFF && b[q + 1] == 0xD9)) {
        q++;
      }
      if (q + 1 >= b.length) return b; // EOI yok: dokunma
      out.add(Uint8List.sublistView(b, p, q + 2));
      return out.takeBytes();
    }
    if (_keep(b, p, marker, len)) out.add(Uint8List.sublistView(b, p, end));
    p = end;
  }
  return b;
}

bool _keep(Uint8List b, int p, int marker, int len) {
  if (marker == 0xFE) return false; // COM
  if (marker < 0xE0 || marker > 0xEF) return true; // DQT, SOF, DHT, DRI…
  if (marker == 0xE0 || marker == 0xEE) return true; // JFIF, Adobe
  if (marker == 0xE2) {
    // Yalnızca ICC renk profili (renkler doğru kalsın).
    const icc = 'ICC_PROFILE';
    if (len < 2 + icc.length) return false;
    for (var i = 0; i < icc.length; i++) {
      if (b[p + 4 + i] != icc.codeUnitAt(i)) return false;
    }
    return true;
  }
  return false; // APP1 (Exif/XMP) ve diğer uygulama bölümleri
}
