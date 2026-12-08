import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

/// Sistem dosya seçicisinin soyutlaması (testlerde sahte sürümü kullanılır).
abstract interface class FilePickerService {
  /// Kullanıcıya bir PDF seçtirir. İptal edilirse `null` döner.
  ///
  /// Not: Android/iOS'ta dönen yol, seçilen dosyanın uygulama önbelleğindeki
  /// kopyasıdır; orijinal dosyanın üzerine bu yolla yazılamaz.
  Future<String?> pickPdf();
}

class SystemFilePickerService implements FilePickerService {
  const SystemFilePickerService();

  @override
  Future<String?> pickPdf() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      // Masaüstünde pencere uygulamaya bağlı (modal): açıkken belge değiştirilemez.
      windowsOptions: const WindowsOptions(lockParentWindow: true),
      linuxOptions: const LinuxOptions(lockParentWindow: true),
    );
    return file?.path;
  }
}

final filePickerServiceProvider = Provider<FilePickerService>((ref) => const SystemFilePickerService());

/// Android/iOS'ta dosya seçicinin uygulama önbelleğine aldığı kopyalar.
///
/// Seçici her seçimde dosyayı `<önbellek>/<kök>/<UUID>/<ad>` biçiminde YENİ bir
/// yola kopyalar (Android: `cache/file_picker`, iOS: `tmp/flutter_file_picker`).
/// Bu yüzden aynı belge "Son açılanlar"da yol ile eşlenemez ve kopyalar birikir.
/// Masaüstünde seçici kopya oluşturmaz: [enabled] `false`, hiçbir şey yapılmaz.
class PickerCopies {
  const PickerCopies({required this.enabled});

  /// Yalnızca Android/iOS'ta `true`.
  final bool enabled;

  /// [path], seçicinin önbellekteki bir kopyası mı?
  bool isCopy(String path) => enabled && isPickerCachePath(path);

  /// Tek bir kopyayı ve (boş kaldıysa) onun UUID klasörünü siler.
  /// Kopya değilse dokunmaz. POSIX'te açık bir dosyayı silmek güvenlidir.
  Future<void> delete(String path) async {
    if (!isCopy(path)) return;
    final file = File(path);
    try {
      if (await file.exists()) await file.delete();
      await file.parent.delete(); // özyinelemesiz: boş değilse hata verir, dokunulmaz
    } on FileSystemException {
      // Silinemezse sorun değil: sistem önbelleği zamanla temizler.
    }
  }

  /// Seçicinin önbellekteki TÜM kopyalarını siler (birleştirme için seçilenler dahil).
  ///
  /// Açık belge ya da süren bir seçim yokken çağrılmalı (ör. ana ekranda
  /// "Listeyi temizle"). Masaüstünde bir şey yapmaz.
  Future<void> clearAll() async {
    if (!enabled) return;
    try {
      await FilePicker.clearTemporaryFiles();
    } on Exception {
      // Temizlik isteğe bağlı: başarısız olursa liste yine de temizlenmiş olur.
    }
  }
}

final pickerCopiesProvider = Provider<PickerCopies>(
  (ref) => PickerCopies(enabled: !kIsWeb && (Platform.isAndroid || Platform.isIOS)),
);

/// Seçici kopyalarının kök klasör adları (android_file_picker / file_picker_darwin).
const _pickerCacheRoots = {'file_picker', 'flutter_file_picker'};

final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false);

/// Yol, seçicinin `<kök>/<UUID>/<ad>` biçimindeki önbellek kopyası gibi mi görünüyor?
///
/// Yalnızca yol yapısına bakar; dosya sistemine erişmez.
bool isPickerCachePath(String path) {
  final uuidDir = p.dirname(path);
  final root = p.dirname(uuidDir);
  return _uuid.hasMatch(p.basename(uuidDir)) && _pickerCacheRoots.contains(p.basename(root));
}
