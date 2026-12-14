import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

export '../../../core/utils/file_names.dart' show exportBaseName;

/// Sayfaların kaydedilebileceği resim biçimleri.
enum PageImageFormat {
  png('png', 'image/png', 'PNG'),
  jpeg('jpg', 'image/jpeg', 'JPEG');

  const PageImageFormat(this.extension, this.mimeType, this.label);

  /// Dosya uzantısı (noktasız).
  final String extension;
  final String mimeType;

  /// Arayüzde gösterilen kısa ad (çevrilmez).
  final String label;
}

/// Sunulan çözünürlükler (dpi): ekran, standart, yüksek.
const List<int> kPageImageDpis = [72, 150, 300];

/// JPEG kalitesi (0–100). Metinde belirgin bozulma olmadan küçük dosya.
const int kPageImageJpegQuality = 90;

/// Tek sayfa resminin en fazla piksel sayısı (~40 MP; 300 dpi'da A2 sığar).
/// Çok büyük sayfalar (ör. afiş) bu sınıra küçültülür: bellek taşmasın.
const int kMaxPageImagePixels = 40000000;

/// Bir kenarın en fazla piksel sayısı (JPEG/PNG okuyucularının çoğu için güvenli).
const int kMaxPageImageSide = 16384;

/// Kullanıcı vazgeçtiğinde [renderPdfPagesToImages] bunu fırlatır.
class PageImageExportCancelled implements Exception {
  const PageImageExportCancelled();

  @override
  String toString() => 'PageImageExportCancelled';
}

// ============================================================ Saf yardımcılar

/// [widthPt] × [heightPt] punto boyutundaki sayfanın [dpi] çözünürlükte piksel boyutu.
///
/// 1 punto = 1/72 inç. Sonuç en az 1 pikseldir; [maxPixels] ve [maxSide]
/// aşılırsa en-boy oranı korunarak küçültülür.
({int width, int height}) pagePixelSize(
  double widthPt,
  double heightPt,
  int dpi, {
  int maxPixels = kMaxPageImagePixels,
  int maxSide = kMaxPageImageSide,
}) {
  var scale = dpi / 72;
  var w = widthPt * scale, h = heightPt * scale;
  // Sınırı aşan sayfalar orantılı küçültülür.
  final side = math.max(w, h);
  if (side > maxSide) {
    final f = maxSide / side;
    w *= f;
    h *= f;
  }
  if (w * h > maxPixels) {
    final f = math.sqrt(maxPixels / (w * h));
    w *= f;
    h *= f;
  }
  return (width: math.max(1, w.round()), height: math.max(1, h.round()));
}

/// Sayfa numarası kaç haneyle yazılmalı (sıralamada doğru dizilsin diye): 9 → 1, 120 → 3.
int pageNumberWidth(int pageCount) => math.max(1, pageCount).toString().length;

/// Sayfa resminin dosya adı: `<ad>-<n>.<uzantı>`; [padTo] haneye kadar sıfırla doldurulur
/// (ör. 150 sayfada `rapor-007.png`).
String pageImageFileName(String baseName, int pageNumber, PageImageFormat format, {int padTo = 1}) =>
    '$baseName-${pageNumber.toString().padLeft(padTo, '0')}.${format.extension}';

/// Aynı adlı dosya varsa kullanılacak ad: 1 → `ad.png`, 2 → `ad (2).png`, 3 → `ad (3).png`.
String numberedFileName(String fileName, int copy) {
  if (copy <= 1) return fileName;
  final ext = p.extension(fileName);
  final stem = fileName.substring(0, fileName.length - ext.length);
  return '$stem ($copy)$ext';
}

/// [fileName] adının [isTaken] ile çakışmayan ilk sürümü (` (2)`, ` (3)` … eklenerek).
String uniqueFileName(String fileName, bool Function(String candidate) isTaken) {
  for (var copy = 1; ; copy++) {
    final candidate = numberedFileName(fileName, copy);
    if (!isTaken(candidate)) return candidate;
  }
}

/// BGRA8888 pikselleri RGB888'e çevirir (alfa atılır: sayfa beyaz zeminde çizilir, opaktır).
Uint8List bgraToRgb(Uint8List bgra, int width, int height) {
  final count = width * height;
  if (bgra.length < count * 4) throw ArgumentError.value(bgra.length, 'bgra', 'Beklenen: ${count * 4} bayt');
  final rgb = Uint8List(count * 3);
  for (var i = 0, o = 0; o < rgb.length; i += 4, o += 3) {
    rgb[o] = bgra[i + 2];
    rgb[o + 1] = bgra[i + 1];
    rgb[o + 2] = bgra[i];
  }
  return rgb;
}

/// BGRA pikselleri PNG ya da JPEG dosya baytlarına çevirir. Ağır iştir: arka plan
/// isolate'ında çağrılmalı ([encodePageImageToFile] bunu yapar).
///
/// PNG'ye [dpi] bilgisi de yazılır (yazdırınca sayfa gerçek boyutunda çıksın).
Uint8List encodePageImage(
  Uint8List bgra,
  int width,
  int height,
  PageImageFormat format, {
  int dpi = 72,
  int jpegQuality = kPageImageJpegQuality,
}) {
  final rgb = bgraToRgb(bgra, width, height);
  final image = img.Image.fromBytes(width: width, height: height, bytes: rgb.buffer, numChannels: 3);
  return switch (format) {
    PageImageFormat.png => img.PngEncoder(
      level: 6,
      pixelDimensions: img.PngPhysicalPixelDimensions.dpi(dpi),
    ).encode(image, singleFrame: true),
    PageImageFormat.jpeg => img.JpegEncoder(
      quality: jpegQuality,
    ).encode(image, chroma: img.JpegChroma.yuv420),
  };
}

/// [pixels] (BGRA) resmini arka plan isolate'ında kodlayıp [outputPath] dosyasına yazar.
///
/// Pikseller [TransferableTypedData] ile kopyalanmadan isolate'a devredilir.
Future<void> encodePageImageToFile(
  TransferableTypedData pixels, {
  required int width,
  required int height,
  required PageImageFormat format,
  required int dpi,
  required String outputPath,
  int jpegQuality = kPageImageJpegQuality,
}) {
  return Isolate.run(() {
    final bgra = pixels.materialize().asUint8List();
    final bytes = encodePageImage(bgra, width, height, format, dpi: dpi, jpegQuality: jpegQuality);
    File(outputPath).writeAsBytesSync(bytes);
  }, debugName: 'pdfree-page-image');
}

// ============================================================ Dosya işlemleri

/// [dir] içinde [fileName] adıyla (varsa ` (2)`, ` (3)` … ekleyerek) YENİ, boş bir dosya
/// oluşturur. Var olan hiçbir dosyanın üzerine yazılmaz (oluşturma "exclusive"dir).
Future<File> createUniqueFile(Directory dir, String fileName, {int maxAttempts = 10000}) async {
  for (var copy = 1; copy <= maxAttempts; copy++) {
    final file = File(p.join(dir.path, numberedFileName(fileName, copy)));
    try {
      return await file.create(exclusive: true);
    } on FileSystemException {
      // Ad doluysa sıradakini dene; başka bir hataysa (izin vb.) bildir.
      if (await FileSystemEntity.type(file.path) == FileSystemEntityType.notFound) rethrow;
    }
  }
  throw FileSystemException('Boş dosya adı bulunamadı', p.join(dir.path, fileName));
}

/// [files] dosyalarını sıkıştırmadan (PNG/JPEG zaten sıkışık) [zipPath] ZIP'ine yazar.
/// Dosyalar diskten parça parça okunur; iş arka plan isolate'ında yapılır.
Future<void> zipFiles(List<String> files, String zipPath) {
  final list = List<String>.of(files);
  return Isolate.run(() {
    final encoder = ZipFileEncoder()..create(zipPath, level: ZipFileEncoder.store);
    try {
      for (final path in list) {
        encoder.addFileSync(File(path), p.basename(path));
      }
    } finally {
      encoder.closeSync();
    }
  }, debugName: 'pdfree-zip');
}

// ============================================================ Sayfaları resme çevirme

/// ★ [pdfPath] PDF'inin TÜM sayfalarını sırayla [dpi] çözünürlükte resme çevirir.
///
/// Her sayfa beyaz zeminde çizilir (PDFium, pdfrx'in arka plan işçisinde), kodlama
/// ayrı bir isolate'ta yapılır ve dosya HEMEN diske yazılır: bellekte aynı anda en
/// fazla [parallelism] + 1 sayfa bulunur. Böylece 100+ sayfada da arayüz donmaz.
///
/// [targetPath] her sayfa (0 tabanlı) için yazılacak dosyanın yolunu verir.
/// [onPageDone] tamamlanan sayfa sayısını bildirir. [shouldStop] `true` dönerse
/// süren işler bitirilip [PageImageExportCancelled] fırlatılır.
///
/// Yazılan dosyaların yollarını sayfa sırasıyla döndürür. Hata ya da iptalde
/// yarım kalan dosyaları silmek çağıranın işidir (yolları [targetPath] verir).
Future<List<String>> renderPdfPagesToImages({
  required String pdfPath,
  required PageImageFormat format,
  required int dpi,
  required FutureOr<String> Function(int pageIndex, int pageCount) targetPath,
  void Function(int done, int total)? onPageDone,
  bool Function()? shouldStop,
  int parallelism = 1,
  int jpegQuality = kPageImageJpegQuality,
}) async {
  final document = await PdfDocument.openFile(pdfPath);
  final pending = <Future<Object?>>[];
  try {
    final pages = document.pages;
    final total = pages.length;
    final written = <String>[];
    var done = 0;

    // En eski işi bekler; hata olduysa (yığın iziyle) yeniden fırlatır.
    Future<void> settleOldest() async {
      final failure = await pending.removeAt(0);
      if (failure is _Failure) Error.throwWithStackTrace(failure.error, failure.stackTrace);
      done++;
      onPageDone?.call(done, total);
    }

    for (var i = 0; i < total; i++) {
      if (shouldStop?.call() ?? false) throw const PageImageExportCancelled();
      final page = pages[i];
      final size = pagePixelSize(page.width, page.height, dpi);
      final image = await page.render(
        width: size.width,
        height: size.height,
        fullWidth: size.width.toDouble(),
        fullHeight: size.height.toDouble(),
        backgroundColor: 0xFFFFFFFF,
      );
      if (image == null) throw StateError('Sayfa ${i + 1} çizilemedi');
      final TransferableTypedData pixels;
      try {
        // Yerel tampondan tek kopya; tampon hemen serbest bırakılır.
        pixels = TransferableTypedData.fromList([image.pixels]);
      } finally {
        image.dispose();
      }
      final target = await targetPath(i, total);
      written.add(target);
      // Bu sayfa çizilirken önceki sayfalar kodlanmaya devam etti; şimdi en fazla
      // [parallelism] kodlama sürecek şekilde yer açılır.
      while (pending.length >= math.max(1, parallelism)) {
        await settleOldest();
      }
      // Beklerken vazgeçildiyse bu sayfa kodlanmaz.
      if (shouldStop?.call() ?? false) throw const PageImageExportCancelled();
      pending.add(
        _capture(
          encodePageImageToFile(
            pixels,
            width: size.width,
            height: size.height,
            format: format,
            // Piksel sınırına takılıp küçültülen sayfada etiket GERÇEK çözünürlüğü söyler
            // (yazdırınca sayfa gerçek boyutunda çıksın).
            dpi: math.max(1, (size.width * 72 / page.width).round()),
            outputPath: target,
            jpegQuality: jpegQuality,
          ),
        ),
      );
    }
    while (pending.isNotEmpty) {
      await settleOldest();
      if (shouldStop?.call() ?? false) throw const PageImageExportCancelled();
    }
    return written;
  } finally {
    // Hata / iptalde de süren kodlamalar bitmeden dönülmez (dosyalar sonra silinebilsin).
    if (pending.isNotEmpty) await Future.wait(pending);
    await document.dispose();
  }
}

/// Hatayı değer olarak taşıyan sarmalayıcı: beklenmeyen ("unhandled") hata oluşmaz.
Future<Object?> _capture(Future<void> task) =>
    task.then<Object?>((_) => null, onError: (Object error, StackTrace stackTrace) => _Failure(error, stackTrace));

@immutable
class _Failure {
  const _Failure(this.error, this.stackTrace);

  final Object error;
  final StackTrace stackTrace;
}
