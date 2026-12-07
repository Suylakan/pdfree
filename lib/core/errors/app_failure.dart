/// Kullanıcıya gösterilebilecek hata türleri.
///
/// Katmanlar arasında istisna (exception) yerine bu tipler taşınır; arayüz,
/// her türü kendi yerelleştirilmiş mesajına çevirir.
sealed class AppFailure implements Exception {
  const AppFailure();
}

/// Dosya diskte bulunamadı (taşınmış ya da silinmiş).
final class FileNotFoundFailure extends AppFailure {
  const FileNotFoundFailure(this.path);
  final String path;
}

/// Dosya PDF değil (uzantı veya %PDF imzası tutmuyor).
final class NotAPdfFailure extends AppFailure {
  const NotAPdfFailure(this.path);
  final String path;
}

/// Kullanıcı şifre sorusunu iptal etti. Hata mesajı gösterilmez.
final class PasswordCancelledFailure extends AppFailure {
  const PasswordCancelledFailure();
}

/// Beklenmeyen açma hatası (bozuk dosya vb.).
final class OpenFailedFailure extends AppFailure {
  const OpenFailedFailure(this.cause);
  final Object cause;

  @override
  String toString() => 'OpenFailedFailure($cause)';
}

/// Kaydetme başarısız. [fileLocked]: hedef dosya başka bir uygulamada açık olabilir.
/// Düzenlemeler korunur.
final class SaveFailedFailure extends AppFailure {
  const SaveFailedFailure(this.cause, {this.fileLocked = false});
  final Object cause;
  final bool fileLocked;

  @override
  String toString() => 'SaveFailedFailure($cause, locked: $fileLocked)';
}
