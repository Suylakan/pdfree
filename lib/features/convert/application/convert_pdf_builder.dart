import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../../core/files/safe_file_writer.dart';
import '../../../core/pdf/export/export_plan.dart';
import '../../../core/pdf/models/page_overlay.dart';
import '../../../core/pdf/pdf_engine.dart';
import '../../document/application/export_plan_builder.dart';
import '../../../core/utils/jpeg_metadata.dart';
import '../../insert/presentation/insert_flow.dart';
import '../domain/convert_layout.dart';

/// PDF'e girecek tek sayfanın resmi ve saat yönünde döndürülmesi (çeyrek tur).
///
/// [asset]'in piksel boyutu DÖNDÜRÜLMEMİŞ hâlidir; sayfada [quarterTurns] uygulanmış görünür.
typedef ConvertPageAsset = ({ImageAsset asset, int quarterTurns});

/// Sayfa resmini gerektiğinde (sırayla, tek tek) hazırlayan işlev: tüm resimler aynı anda
/// bellekte çözülmüş durmaz.
typedef ConvertPageLoader = Future<ConvertPageAsset> Function();

/// Düzenlenmemiş bir resim dosyasının baytlarını PDF'e gömülmeye hazırlar.
///
/// JPEG olduğu gibi gömülür (kalite kaybı yok). EXIF ile yalnızca DÖNDÜRÜLMÜŞ telefon
/// fotoğrafları (yön 3/6/8) da yeniden kodlanmaz: dönüş sayfaya yerleştirirken uygulanır
/// (PDF görüntüleyiciler EXIF'i yok sayar). Diğer durumlar [prepareImageAsset]'e bırakılır.
Future<ConvertPageAsset> prepareConvertAsset(Uint8List bytes, {int quarterTurns = 0}) async {
  final exifTurns = switch (readJpegExifOrientation(bytes)) {
    3 => 2,
    6 => 1,
    8 => 3,
    _ => 0,
  };
  if (exifTurns != 0) {
    final upright = await _uprightSize(bytes);
    // Ham JPEG'in (döndürülmemiş) boyutu.
    final raw = exifTurns.isOdd ? upright.flipped : upright;
    return (
      // Konum (GPS) gibi kişisel üst veriler atılır; resim verisi aynen kalır.
      asset: ImageAsset(
        bytes: stripJpegMetadata(bytes),
        isJpeg: true,
        pixelWidth: raw.width.round(),
        pixelHeight: raw.height.round(),
      ),
      quarterTurns: (exifTurns + quarterTurns) & 3,
    );
  }
  // iPhone (HEIC) vb. fotoğraflar JPEG olur: ham piksel tutulmaz, bellek ve PDF küçük kalır.
  return (asset: await prepareImageAsset(bytes, photoAsJpeg: true), quarterTurns: quarterTurns & 3);
}

/// Resmin dik (EXIF yönü uygulanmış) boyutu; yalnızca başlık okunur, resim çözülmez.
Future<ui.Size> _uprightSize(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final size = ui.Size(descriptor.width.toDouble(), descriptor.height.toDouble());
    descriptor.dispose();
    return size;
  } finally {
    buffer.dispose();
  }
}

/// [pages] resimlerinden, [options] düzeniyle bir [ExportPlan] kurar (her resim kendi sayfasında).
///
/// Resimler sırayla hazırlanır; [onProgress] 0..1 bildirir.
Future<ExportPlan> buildImagesPlan(
  List<ConvertPageLoader> pages,
  ConvertOptions options, {
  void Function(double progress)? onProgress,
}) async {
  final result = <ExportPage>[];
  for (var i = 0; i < pages.length; i++) {
    final (:asset, :quarterTurns) = await pages[i]();
    final turns = quarterTurns & 3;
    final pixels = ui.Size(asset.pixelWidth.toDouble(), asset.pixelHeight.toDouble());
    final layout = layoutImagePage(rotatedSize(pixels, turns), options);
    // BoxMapping'in dönüşü "sayfa döndürülünce dik görünsün" anlamındadır (saat yönünün
    // tersine yerleştirir); resmi saat yönünde döndürmek için tersi verilir.
    final op = await ExportPlanBuilder.imageOpFor(asset, layout.imageRect, quarterTurns: (-turns) & 3);
    if (op == null) throw const FormatException('Resim çözülemedi');
    result.add(ExportPage.blank(layout.pageSize, ops: [op]));
    onProgress?.call((i + 1) / pages.length);
  }
  return ExportPlan(pages: result);
}

/// Resimlerden PDF'i üretir ve [destination]'a yazar (geçici dosya + atomik taşıma).
///
/// [destination] kendi özel klasöründe olmalıdır. PDF işi motorun arka plan işçisinde yapılır.
Future<void> createImagesPdf({
  required PdfEngine engine,
  required List<ConvertPageLoader> pages,
  required ConvertOptions options,
  required String destination,
  void Function(double progress)? onProgress,
}) async {
  if (pages.isEmpty) throw ArgumentError.value(pages, 'pages', 'boş');
  // İlerleme: resimlerin hazırlanması %60, PDF'in yazılması %40.
  final plan = await buildImagesPlan(pages, options, onProgress: (v) => onProgress?.call(v * 0.6));
  final temp = await engine.exportToTemp(
    plan,
    nearPath: destination,
    onProgress: (v) => onProgress?.call(0.6 + v * 0.4),
  );
  try {
    await SafeFileWriter.commit(temp, destination);
  } catch (_) {
    await SafeFileWriter.discard(temp);
    rethrow;
  }
  onProgress?.call(1);
}
