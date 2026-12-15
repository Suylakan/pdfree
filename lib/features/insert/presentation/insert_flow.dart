import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/pdf/models/page_geometry.dart';
import '../../../core/pdf/models/page_overlay.dart';
import '../../../core/utils/ids.dart';
import '../../../core/utils/jpeg_metadata.dart';
import '../../../l10n/app_localizations.dart';
import '../../annotate/application/editor_tools.dart';
import '../../document/application/document_controller.dart';
import '../../document/domain/page_ref.dart';
import '../../signature/presentation/signature_sheet.dart';

/// Gömülecek resimler için üst sınır: daha büyükleri (olduğu gibi gömülen JPEG hariç) küçültülür.
const int _maxImageSide = 2400;

/// Resmi seçtirir ve geçerli sayfanın ortasına yerleştirir.
Future<void> insertImage(WidgetRef ref, BuildContext context, {required PdfPage page, required PageRef pageRef}) async {
  final picked = await FilePicker.pickFile(type: FileType.image);
  final path = picked?.path;
  if (path == null || !context.mounted) return;
  try {
    final asset = await prepareImageAsset(await File(path).readAsBytes());
    final geometry = _geometryOf(page);
    final width = geometry.rotatedSize.width * 0.45;
    final rect = _centeredRect(geometry, Size(width, width / asset.aspectRatio));
    final overlay = ImageOverlay(id: newId('o'), rect: rect, quarterTurns: geometry.quarterTurns, assetId: newId('img'));
    ref.read(documentControllerProvider.notifier).addImageOverlay(pageRef.id, overlay, asset);
    _selectAndSwitchToSelect(ref, pageRef.id, overlay.id);
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).imageTooLarge), behavior: SnackBarBehavior.floating),
    );
  }
}

/// İmza seçtirir / çizdirir ve geçerli sayfaya yerleştirir.
///
/// [into] verilirse (ör. PDF'teki imza alanı; sayfa uzayında) imza o kutuya
/// en-boy oranı korunarak sığdırılır; yoksa sayfanın ortasına konur.
Future<void> insertSignature(
  WidgetRef ref,
  BuildContext context, {
  required PdfPage page,
  required PageRef pageRef,
  Rect? into,
}) async {
  final signature = await showSignatureSheet(context);
  if (signature == null || !context.mounted) return;
  final geometry = _geometryOf(page);
  final Rect rect;
  if (into != null) {
    final box = geometry.rectToView(into);
    var size = Size(box.width, box.width / signature.aspectRatio);
    if (size.height > box.height) size = Size(box.height * signature.aspectRatio, box.height);
    rect = geometry.rectToPage(Rect.fromCenter(center: box.center, width: size.width, height: size.height));
  } else {
    final width = geometry.rotatedSize.width * 0.3;
    rect = _centeredRect(geometry, Size(width, width / signature.aspectRatio));
  }
  final overlay = SignatureOverlay(
    id: newId('o'),
    rect: rect,
    quarterTurns: geometry.quarterTurns,
    strokes: signature.strokes,
    color: signature.color,
    strokeWidthRatio: signature.strokeWidthRatio,
  );
  ref.read(documentControllerProvider.notifier).upsertOverlay(pageRef.id, overlay);
  _selectAndSwitchToSelect(ref, pageRef.id, overlay.id);
}

/// Resim baytlarını gömülmeye hazırlar: JPEG olduğu gibi kalır (kalite kaybı yok),
/// diğer biçimler gerekirse küçültülüp PNG'ye çevrilir.
///
/// EXIF yön etiketi taşıyan JPEG (telefon fotoğrafları) da PNG'ye çevrilir:
/// Flutter çözerken resmi EXIF'e göre döndürür, ama PDF görüntüleyiciler EXIF'i
/// yok sayar; ham JPEG gömülseydi kaydedilen dosyada yan/ters ve basık görünürdü.
Future<ImageAsset> prepareImageAsset(Uint8List bytes, {bool photoAsJpeg = false}) async {
  final isJpeg = _isJpeg(bytes);
  // Boyut yalnızca başlıktan okunur (resmi tam çözmek gereksiz bellek harcar).
  // Boyutlar EXIF yönü uygulanmış (ekranda görünen) hâldir.
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final int width;
  final int height;
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    width = descriptor.width;
    height = descriptor.height;
    descriptor.dispose();
  } finally {
    buffer.dispose();
  }

  if (isJpeg && readJpegExifOrientation(bytes) == 1) {
    // Kalite kaybı yok; yalnızca konum (GPS) gibi kişisel üst veriler atılır.
    return ImageAsset(bytes: stripJpegMetadata(bytes), isJpeg: true, pixelWidth: width, pixelHeight: height);
  }

  final longest = width > height ? width : height;
  if (longest <= _maxImageSide && _isPng(bytes)) {
    return ImageAsset(bytes: bytes, isJpeg: false, pixelWidth: width, pixelHeight: height);
  }
  // Büyük, PNG olmayan (HEIC, WebP, GIF, BMP…) ya da EXIF ile döndürülmüş JPEG resmi
  // dik çözülmüş pikselleriyle yeniden kodlanır.
  final scale = longest > _maxImageSide ? _maxImageSide / longest : 1.0;
  final codec = await ui.instantiateImageCodec(
    bytes,
    targetWidth: (width * scale).round(),
    targetHeight: (height * scale).round(),
  );
  final resized = (await codec.getNextFrame()).image;
  codec.dispose();
  try {
    // Fotoğraf (PNG / GIF değil) ve saydamlık yoksa JPEG: bellekte ve PDF'te çok daha küçük
    // (ham piksel yerine birkaç yüz KB). Ekran görüntüsü gibi PNG'ler kayıpsız kalır.
    if (photoAsJpeg && !_isPng(bytes) && !_isGif(bytes)) {
      final rgba = await resized.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      if (rgba != null) {
        final w = resized.width;
        final h = resized.height;
        final pixels = rgba.buffer.asUint8List();
        final jpeg = await Isolate.run(() => encodeOpaqueJpeg(pixels, w, h));
        if (jpeg != null) return ImageAsset(bytes: jpeg, isJpeg: true, pixelWidth: w, pixelHeight: h);
      }
    }
    final png = await resized.toByteData(format: ui.ImageByteFormat.png);
    return ImageAsset(bytes: png!.buffer.asUint8List(), isJpeg: false, pixelWidth: resized.width, pixelHeight: resized.height);
  } finally {
    resized.dispose();
  }
}

/// RGBA pikselleri JPEG'e (kalite 90) çevirir; saydam piksel varsa `null` (PNG kalmalı).
Uint8List? encodeOpaqueJpeg(Uint8List rgba, int width, int height) {
  for (var i = 3; i < rgba.length; i += 4) {
    if (rgba[i] != 255) return null;
  }
  final image = img.Image.fromBytes(width: width, height: height, bytes: rgba.buffer, numChannels: 4);
  return img.encodeJpg(image, quality: 90);
}

bool _isGif(Uint8List b) => b.length > 3 && b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46;

bool _isPng(Uint8List b) => b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;

bool _isJpeg(Uint8List b) => b.length > 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;

/// JPEG'in EXIF yön etiketini (Orientation, 0x0112) okur.
///
/// 1 = normal; 2..8 = aynalama ve/veya döndürme. JPEG değilse, etiket yoksa ya da
/// veri bozuksa 1 döner (hiç hata fırlatmaz). Her iki bayt sırası (II / MM) desteklenir.
int readJpegExifOrientation(Uint8List bytes) {
  if (!_isJpeg(bytes)) return 1;
  final data = ByteData.sublistView(bytes);
  var offset = 2; // SOI (FF D8) sonrası
  while (offset + 4 <= bytes.length) {
    if (bytes[offset] != 0xFF) return 1; // bozuk işaretçi
    final marker = bytes[offset + 1];
    if (marker == 0xFF) {
      offset++; // doldurma baytı
      continue;
    }
    // Uzunluk alanı olmayan işaretçiler: TEM, RST0..7
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      offset += 2;
      continue;
    }
    // Görüntü verisi (SOS) ya da dosya sonu (EOI): bundan sonra EXIF gelmez.
    if (marker == 0xDA || marker == 0xD9) return 1;
    final length = data.getUint16(offset + 2); // uzunluk baytlarını da içerir
    final start = offset + 4;
    final end = offset + 2 + length;
    if (length < 2 || end > bytes.length) return 1;
    // APP1 + "Exif\0\0" başlığı; ardından TIFF yapısı gelir.
    if (marker == 0xE1 && end - start >= 6 && _hasExifHeader(bytes, start)) {
      final orientation = _tiffOrientation(data, start + 6, end);
      if (orientation != null) return orientation;
    }
    offset = end;
  }
  return 1;
}

bool _hasExifHeader(Uint8List b, int i) =>
    b[i] == 0x45 && b[i + 1] == 0x78 && b[i + 2] == 0x69 && b[i + 3] == 0x66 && b[i + 4] == 0 && b[i + 5] == 0;

/// TIFF başlığından (IFD0) yön etiketini okur; bulunamazsa `null`.
int? _tiffOrientation(ByteData data, int tiff, int end) {
  if (tiff + 8 > end) return null;
  final Endian endian;
  switch (data.getUint16(tiff)) {
    case 0x4949: // "II"
      endian = Endian.little;
    case 0x4D4D: // "MM"
      endian = Endian.big;
    default:
      return null;
  }
  if (data.getUint16(tiff + 2, endian) != 42) return null;
  final ifd = tiff + data.getUint32(tiff + 4, endian); // ofsetler TIFF başına göredir
  if (ifd + 2 > end) return null;
  final count = data.getUint16(ifd, endian);
  for (var i = 0; i < count; i++) {
    final entry = ifd + 2 + i * 12; // etiket(2) tür(2) adet(4) değer(4)
    if (entry + 12 > end) return null;
    if (data.getUint16(entry, endian) != 0x0112) continue;
    final value = switch (data.getUint16(entry + 2, endian)) {
      3 => data.getUint16(entry + 8, endian), // SHORT (standart)
      // LONG (standart dışı): Flutter (Skia) bunu uygulamadığı için küçük resim ve PDF
      // tutarlı kalsın diye döndürme sayılmaz.
      _ => 1,
    };
    return value >= 1 && value <= 8 ? value : 1;
  }
  return null;
}

PageGeometry _geometryOf(PdfPage page) {
  final turns = page.rotation.index;
  final unrotated = PageGeometry.unrotate(Size(page.width, page.height), turns);
  final rotated = turns.isOdd ? Size(unrotated.height, unrotated.width) : unrotated;
  // Ölçek 1: görünüm koordinatı = döndürülmüş sayfa puntosu
  return PageGeometry(unrotatedSize: unrotated, quarterTurns: turns, viewRect: Offset.zero & rotated);
}

/// Ekranda (döndürülmüş görünümde) sayfanın ortasına yerleşen kutunun sayfa koordinatı.
Rect _centeredRect(PageGeometry geometry, Size viewSize) {
  final center = geometry.viewRect.center;
  final view = Rect.fromCenter(center: center, width: viewSize.width, height: viewSize.height);
  return geometry.rectToPage(view);
}

void _selectAndSwitchToSelect(WidgetRef ref, String pageId, String overlayId) {
  ref.read(editorToolProvider.notifier).select(EditorTool.select);
  ref.read(overlaySelectionProvider.notifier).select(pageId, overlayId);
}
