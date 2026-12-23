import 'dart:io';

import 'export/export_plan.dart';
import 'models/form_field.dart';
import 'models/glyph_directions.dart';
import 'models/source_document.dart';
import 'postprocess/pdf_text_patch.dart';
import 'text_lines.dart';

/// Şifre sorusu: kaçıncı deneme olduğu bilgisiyle birlikte.
class PasswordRequest {
  const PasswordRequest({required this.fileName, required this.attempt});

  final String fileName;

  /// 1'den başlar. 1'den büyükse bir önceki şifre yanlıştı.
  final int attempt;

  bool get isRetry => attempt > 1;
}

/// Kullanıcıya şifre soran geri çağırım. `null` dönerse kullanıcı vazgeçmiştir.
typedef PasswordPrompt = Future<String?> Function(PasswordRequest request);

/// Görünümdeki / çıktıdaki bir sayfanın tarifi.
typedef PageSpec = ({String sourceId, int sourceIndex, int quarterTurns});

/// ★ PDF işlemleri katmanının arayüzü.
///
/// Arayüz ve iş mantığı yalnızca bu sözleşmeyi bilir. Bugünkü uygulaması
/// pdfrx/PDFium (`PdfrxPdfEngine`); ileride bir işlem için başka bir kütüphane
/// gerekirse yalnızca bu katman değişir.
abstract interface class PdfEngine {
  /// [path] dosyasını açar. Şifreliyse [promptPassword] ile şifre sorulur.
  ///
  /// Kullanıcı şifreyi iptal ederse `PasswordCancelledFailure` fırlatılır.
  Future<SourceDocument> open(String path, {required PasswordPrompt promptPassword});

  /// Belgeyi kapatır ve belleği serbest bırakır.
  Future<void> close(String sourceId);

  /// Ekranda gösterilecek "birleşik görünüm belgesi"ni oluşturur.
  Future<void> createView(String viewId);

  /// Görünüm belgesinin sayfalarını günceller (silme, sıralama, döndürme anında yansır).
  void updateView(String viewId, List<PageSpec> pages);

  Future<void> disposeView(String viewId);

  /// Kaynağın form alanlarını okur (form yoksa boş).
  Future<FormInfo> readForm(String sourceId);

  /// Kaynağın [pageIndex] sayfasındaki metin nesneleri (metin düzenleme için).
  Future<List<PdfTextObject>> readTextObjects(String sourceId, int pageIndex);

  /// Kaynağın [pageIndex] sayfasındaki karakterlerin okuma yönleri.
  Future<GlyphDirections> readGlyphDirections(String sourceId, int pageIndex);

  /// [plan]'a göre yeni bir PDF üretir ve [nearPath] ile AYNI klasörde geçici bir
  /// dosyaya yazar; geçici dosyanın yolunu döndürür. Asıl hedefe taşıma işini
  /// çağıran yapar (orijinalin üzerine yazmadan önce dosya tutamaçları kapatılmalı).
  ///
  /// [onProgress] 0..1 arası ilerleme bildirir (sıkıştırma gibi uzun işlerde).
  Future<String> exportToTemp(ExportPlan plan, {required String nearPath, void Function(double)? onProgress});
}

/// Düzenlenen özgün metin, kaydederken belgede bulunamadı (dosya dışarıda değişmiş).
class TextEditMismatchException implements Exception {
  const TextEditMismatchException();

  @override
  String toString() => 'TextEditMismatchException';
}

/// Sayfanın içeriği, metni güvenle değiştirilemeyecek biçimde kurulmuş. Kaydetme durur:
/// yanlış metni silmektense kullanıcı o sayfadaki metin düzenlemesini geri alır.
class TextEditUnsupportedException implements Exception {
  const TextEditUnsupportedException(this.pageIndex);

  final int pageIndex;

  @override
  String toString() => 'TextEditUnsupportedException(sayfa ${pageIndex + 1})';
}

/// Yeni metindeki bir karakter gömülü fontta yok.
class TextEditGlyphException implements Exception {
  const TextEditGlyphException();

  @override
  String toString() => 'TextEditGlyphException';
}

/// Kaynak dosya, açıldıktan sonra başka bir uygulama tarafından değiştirildi.
class SourceChangedException implements Exception {
  const SourceChangedException(this.path);

  final String path;

  @override
  String toString() => 'SourceChangedException($path)';
}

/// PDFium'un ham çıktısını son hâline getiren işlem: artıkları temizleme,
/// sıkıştırma ve şifreleme. [input] okunur, [output] yazılır.
typedef PdfPostProcessor =
    Future<void> Function(
      String input,
      String output, {
      String? password,
      CompressionLevel compression,
      List<PageTextPatch> textPatches,
      void Function(double progress)? onProgress,
    });

/// Hiçbir şey yapmayan son işlem (yalnızca kopyalar). Şifre ya da metin düzenlemesi istenirse hata verir.
Future<void> copyPostProcessor(
  String input,
  String output, {
  String? password,
  CompressionLevel compression = CompressionLevel.none,
  List<PageTextPatch> textPatches = const [],
  void Function(double progress)? onProgress,
}) async {
  if (password != null && password.isNotEmpty) throw UnsupportedError('Şifreleme desteklenmiyor');
  if (textPatches.isNotEmpty) throw UnsupportedError('Metin düzenleme desteklenmiyor');
  await File(input).copy(output);
}
