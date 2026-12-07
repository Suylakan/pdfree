import 'export/export_plan.dart';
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

  /// [plan]'a göre yeni bir PDF üretir ve [nearPath] ile AYNI klasörde geçici bir
  /// dosyaya yazar; geçici dosyanın yolunu döndürür. Asıl hedefe taşıma işini
  /// çağıran yapar (orijinalin üzerine yazmadan önce dosya tutamaçları kapatılmalı).
  Future<String> exportToTemp(ExportPlan plan, {required String nearPath});
}
