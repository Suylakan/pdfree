import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/pdf/models/page_geometry.dart';
import '../../../core/pdf/models/page_overlay.dart';
import '../../../core/utils/ids.dart';
import '../../../l10n/app_localizations.dart';
import '../../annotate/application/editor_tools.dart';
import '../../document/application/document_controller.dart';
import '../../document/domain/page_ref.dart';
import '../../signature/presentation/signature_sheet.dart';

/// Gömülecek resimler için üst sınır: daha büyükleri (JPEG hariç) küçültülür.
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
Future<void> insertSignature(
  WidgetRef ref,
  BuildContext context, {
  required PdfPage page,
  required PageRef pageRef,
}) async {
  final signature = await showSignatureSheet(context);
  if (signature == null || !context.mounted) return;
  final geometry = _geometryOf(page);
  final width = geometry.rotatedSize.width * 0.3;
  final rect = _centeredRect(geometry, Size(width, width / signature.aspectRatio));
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
Future<ImageAsset> prepareImageAsset(Uint8List bytes) async {
  final isJpeg = bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
  final descriptorCodec = await ui.instantiateImageCodec(bytes);
  final frame = await descriptorCodec.getNextFrame();
  final width = frame.image.width;
  final height = frame.image.height;
  frame.image.dispose();
  descriptorCodec.dispose();

  if (isJpeg) return ImageAsset(bytes: bytes, isJpeg: true, pixelWidth: width, pixelHeight: height);

  final longest = width > height ? width : height;
  if (longest <= _maxImageSide && _isPng(bytes)) {
    return ImageAsset(bytes: bytes, isJpeg: false, pixelWidth: width, pixelHeight: height);
  }
  // Büyük ya da PNG olmayan (WebP, GIF, BMP…) resmi PNG olarak yeniden kodla.
  final scale = longest > _maxImageSide ? _maxImageSide / longest : 1.0;
  final codec = await ui.instantiateImageCodec(
    bytes,
    targetWidth: (width * scale).round(),
    targetHeight: (height * scale).round(),
  );
  final resized = (await codec.getNextFrame()).image;
  codec.dispose();
  final png = await resized.toByteData(format: ui.ImageByteFormat.png);
  final asset = ImageAsset(
    bytes: png!.buffer.asUint8List(),
    isJpeg: false,
    pixelWidth: resized.width,
    pixelHeight: resized.height,
  );
  resized.dispose();
  return asset;
}

bool _isPng(Uint8List b) => b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;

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
