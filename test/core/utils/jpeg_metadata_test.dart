import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfree/core/utils/jpeg_metadata.dart';
import 'package:pdfree/features/insert/presentation/insert_flow.dart';

/// Bölüm: işaretçi + uzunluk + veri.
List<int> _segment(int marker, List<int> data) => [0xFF, marker, (data.length + 2) >> 8, (data.length + 2) & 0xFF, ...data];

void main() {
  final base = img.encodeJpg(img.Image(width: 8, height: 8)..clear(img.ColorRgb8(200, 50, 50)), quality: 90);

  /// Gerçek JPEG'in SOI'sinden sonra verilen bölümleri ekler, sonuna ek veri koyar.
  Uint8List withSegments(List<List<int>> segments, {List<int> trailing = const []}) =>
      Uint8List.fromList([0xFF, 0xD8, for (final s in segments) ...s, ...base.sublist(2), ...trailing]);

  test('Exif (GPS), XMP, MPF, yorum ve EOI sonrası veri atılır; ICC ve resim kalır', () {
    final gps = 'Exif\u0000\u0000GPSKONUM41.0N29.0E'.codeUnits;
    final xmp = 'http://ns.adobe.com/xap/1.0/\u0000<x:xmpmeta>GIZLI</x:xmpmeta>'.codeUnits;
    final mpf = 'MPF\u0000extra'.codeUnits;
    final icc = 'ICC_PROFILE\u0000\u0001\u0001profil'.codeUnits;
    final input = withSegments(
      [_segment(0xE1, gps), _segment(0xE1, xmp), _segment(0xE2, mpf), _segment(0xE2, icc), _segment(0xFE, 'yorum'.codeUnits)],
      trailing: [0xFF, 0xD8, ...'EKRESIM'.codeUnits, 0xFF, 0xD9],
    );
    final out = stripJpegMetadata(input);
    final text = String.fromCharCodes(out);
    expect(text, isNot(contains('GPSKONUM')));
    expect(text, isNot(contains('GIZLI')));
    expect(text, isNot(contains('MPF')));
    expect(text, isNot(contains('yorum')));
    expect(text, isNot(contains('EKRESIM')));
    expect(text, contains('ICC_PROFILE'));
    // Resim hâlâ çözülüyor ve aynı.
    final decoded = img.decodeJpg(out)!;
    expect(decoded.width, 8);
    expect(out.sublist(out.length - 2), [0xFF, 0xD9]);
  });

  test('JPEG değilse ya da yapı bozuksa veri olduğu gibi döner', () {
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);
    expect(identical(stripJpegMetadata(png), png), isTrue);
    final broken = Uint8List.fromList([0xFF, 0xD8, 0x12, 0x34]);
    expect(identical(stripJpegMetadata(broken), broken), isTrue);
  });

  test('saydamlığı olmayan resim JPEG olur, saydam olan olmaz', () {
    final opaque = Uint8List.fromList(List.generate(4 * 4 * 4, (i) => i % 4 == 3 ? 255 : 100));
    final jpeg = encodeOpaqueJpeg(opaque, 4, 4);
    expect(jpeg, isNotNull);
    expect(jpeg!.sublist(0, 2), [0xFF, 0xD8]);
    final transparent = Uint8List.fromList(List.generate(4 * 4 * 4, (i) => i % 4 == 3 ? 128 : 100));
    expect(encodeOpaqueJpeg(transparent, 4, 4), isNull);
  });
}
