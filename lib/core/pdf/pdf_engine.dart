import 'models/source_document.dart';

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

/// ★ PDF işlemleri katmanının arayüzü.
///
/// Arayüz ve iş mantığı yalnızca bu sözleşmeyi bilir. Bugünkü uygulaması
/// pdfrx/PDFium ([PdfrxPdfEngine]); ileride bir işlem için başka bir kütüphane
/// gerekirse yalnızca bu katman değişir.
abstract interface class PdfEngine {
  /// [path] dosyasını açar. Şifreliyse [promptPassword] ile şifre sorulur.
  ///
  /// Kullanıcı şifreyi iptal ederse `PasswordCancelledFailure` fırlatılır.
  Future<SourceDocument> open(String path, {required PasswordPrompt promptPassword});

  /// Belgeyi kapatır ve belleği serbest bırakır.
  Future<void> close(String sourceId);
}
