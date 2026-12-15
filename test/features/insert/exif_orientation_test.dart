import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfree/features/insert/presentation/insert_flow.dart';

/// Elle kurulmuş TIFF (IFD0: Make + Orientation).
Uint8List _tiff(int orientation, {required bool littleEndian, int type = 3}) {
  final e = littleEndian ? Endian.little : Endian.big;
  final d = ByteData(8 + 2 + 2 * 12 + 4);
  final order = littleEndian ? 0x49 : 0x4D; // "II" / "MM"
  d
    ..setUint8(0, order)
    ..setUint8(1, order)
    ..setUint16(2, 42, e)
    ..setUint32(4, 8, e) // IFD0 ofseti
    ..setUint16(8, 2, e); // 2 kayıt
  // 1. kayıt: Make (ASCII, 4 bayt, değer alanına sığar)
  var p = 10;
  d
    ..setUint16(p, 0x010F, e)
    ..setUint16(p + 2, 2, e)
    ..setUint32(p + 4, 4, e);
  for (final (i, c) in 'abc\u0000'.codeUnits.indexed) {
    d.setUint8(p + 8 + i, c);
  }
  // 2. kayıt: Orientation
  p += 12;
  d
    ..setUint16(p, 0x0112, e)
    ..setUint16(p + 2, type, e)
    ..setUint32(p + 4, 1, e);
  if (type == 4) {
    d.setUint32(p + 8, orientation, e);
  } else {
    d.setUint16(p + 8, orientation, e);
  }
  d.setUint32(p + 12, 0, e); // sonraki IFD yok
  return d.buffer.asUint8List();
}

List<int> _segment(int marker, List<int> payload) => [
  0xFF,
  marker,
  (payload.length + 2) >> 8,
  (payload.length + 2) & 0xFF,
  ...payload,
];

/// Yalnızca başlıklardan oluşan JPEG: SOI, APP0 (JFIF), [XMP], [Exif], SOS, EOI.
Uint8List _jpeg({Uint8List? tiff, bool xmpFirst = false, bool exifAfterSos = false}) {
  final exif = tiff == null ? const <int>[] : _segment(0xE1, [...ascii.encode('Exif'), 0, 0, ...tiff]);
  return Uint8List.fromList([
    0xFF, 0xD8, // SOI
    ..._segment(0xE0, [...ascii.encode('JFIF'), 0, 1, 1, 0, 0, 1, 0, 1, 0, 0]),
    if (xmpFirst) ..._segment(0xE1, [...ascii.encode('http://ns.adobe.com/xap/1.0/'), 0, ...ascii.encode('<x/>')]),
    if (!exifAfterSos) ...exif,
    ..._segment(0xDA, const [0]), // SOS
    if (exifAfterSos) ...exif,
    0xFF, 0xD9, // EOI
  ]);
}

/// 16x8 JPEG: sol yarısı kırmızı, sağ yarısı mavi; istenirse EXIF yönü yazılır.
Uint8List _photo({int? orientation}) {
  final image = img.Image(width: 16, height: 8);
  for (var y = 0; y < 8; y++) {
    for (var x = 0; x < 16; x++) {
      x < 8 ? image.setPixelRgb(x, y, 255, 0, 0) : image.setPixelRgb(x, y, 0, 0, 255);
    }
  }
  if (orientation != null) image.exif.imageIfd.orientation = orientation;
  return img.encodeJpg(image, quality: 95);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('readJpegExifOrientation', () {
    test('küçük-endian (II) TIFF: yön okunur', () {
      expect(readJpegExifOrientation(_jpeg(tiff: _tiff(6, littleEndian: true))), 6);
    });

    test('büyük-endian (MM) TIFF: yön okunur', () {
      expect(readJpegExifOrientation(_jpeg(tiff: _tiff(8, littleEndian: false))), 8);
    });

    test('önce XMP APP1 gelse de Exif bulunur', () {
      expect(readJpegExifOrientation(_jpeg(tiff: _tiff(3, littleEndian: false), xmpFirst: true)), 3);
    });

    test('standart dışı LONG türü döndürme sayılmaz (Flutter da uygulamaz; küçük resim ile PDF aynı kalsın)', () {
      expect(readJpegExifOrientation(_jpeg(tiff: _tiff(5, littleEndian: true, type: 4))), 1);
    });

    test('EXIF yok, JPEG değil, boş veri ya da SOS sonrası Exif → 1', () {
      expect(readJpegExifOrientation(_jpeg()), 1);
      expect(readJpegExifOrientation(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0])), 1);
      expect(readJpegExifOrientation(Uint8List(0)), 1);
      expect(readJpegExifOrientation(_jpeg(tiff: _tiff(6, littleEndian: true), exifAfterSos: true)), 1);
    });

    test('geçersiz yön değeri (0, 9) → 1', () {
      expect(readJpegExifOrientation(_jpeg(tiff: _tiff(0, littleEndian: true))), 1);
      expect(readJpegExifOrientation(_jpeg(tiff: _tiff(9, littleEndian: false))), 1);
    });

    test('kesik / bozuk veride hata fırlatmaz', () {
      final bytes = _jpeg(tiff: _tiff(6, littleEndian: false), xmpFirst: true);
      for (var n = 0; n <= bytes.length; n++) {
        final part = Uint8List.sublistView(bytes, 0, n);
        expect(() => readJpegExifOrientation(part), returnsNormally, reason: 'ilk $n bayt');
      }
      // TIFF ofseti dosya dışını gösteriyor
      final broken = _tiff(6, littleEndian: true);
      ByteData.sublistView(broken).setUint32(4, 0x7FFFFFF0, Endian.little);
      expect(readJpegExifOrientation(_jpeg(tiff: broken)), 1);
    });

    test('image paketiyle kodlanmış gerçek JPEG', () {
      expect(readJpegExifOrientation(_photo(orientation: 6)), 6);
      expect(readJpegExifOrientation(_photo()), 1);
    });
  });

  group('prepareImageAsset', () {
    test('EXIF yönü olmayan JPEG yeniden sıkıştırılmadan gömülür (yalnızca üst veri atılır)', () async {
      final bytes = _photo();
      final asset = await prepareImageAsset(bytes);
      expect(asset.isJpeg, isTrue);
      // Resim verisi (SOS'tan EOI'ye) aynen korunur.
      final sos = String.fromCharCodes(bytes).indexOf(String.fromCharCodes([0xFF, 0xDA]));
      final tail = bytes.sublist(sos);
      final out = asset.bytes;
      expect(out.sublist(out.length - tail.length), tail);
      expect((asset.pixelWidth, asset.pixelHeight), (16, 8));
    });

    test('EXIF ile döndürülmüş JPEG dik PNG olarak yeniden kodlanır', () async {
      // Yön 6: "90° saat yönünde döndürerek göster" → ham sol kenar üste gelir.
      final asset = await prepareImageAsset(_photo(orientation: 6));
      expect(asset.isJpeg, isFalse, reason: 'ham JPEG PDF\'te yan görünürdü');
      expect((asset.pixelWidth, asset.pixelHeight), (8, 16));

      final png = img.decodePng(asset.bytes)!;
      expect((png.width, png.height), (8, 16));
      final top = png.getPixel(4, 2);
      final bottom = png.getPixel(4, 13);
      expect(top.r, greaterThan(180), reason: 'üst yarı kırmızı');
      expect(top.b, lessThan(80));
      expect(bottom.b, greaterThan(180), reason: 'alt yarı mavi');
      expect(bottom.r, lessThan(80));
    });
  });
}
