import '../export/export_plan.dart';
import 'pdf_rewriter.dart';
import 'pdf_text_patch.dart';

/// Kaydetmenin son adımı: PDFium çıktısını temizler (silinen sayfaların artıkları),
/// sıkıştırır ve gerekirse AES-256 ile şifreler. Arka plan isolate'inde çalışır.
///
/// `PdfPostProcessor` imzasıyla uyumludur (motor bunu varsayılan olarak kullanır).
Future<void> rewriterPostProcessor(
  String input,
  String output, {
  String? password,
  CompressionLevel compression = CompressionLevel.none,
  List<PageTextPatch> textPatches = const [],
  void Function(double progress)? onProgress,
}) async {
  await rewritePdf(
    inputPath: input,
    outputPath: output,
    options: RewriteOptions(
      imageCompression: switch (compression) {
        CompressionLevel.none => ImageCompression.none,
        CompressionLevel.high => ImageCompression.high,
        CompressionLevel.balanced => ImageCompression.balanced,
        CompressionLevel.small => ImageCompression.small,
      },
      userPassword: (password?.isEmpty ?? true) ? null : password,
      textPatches: textPatches,
    ),
    onProgress: onProgress,
  );
}
