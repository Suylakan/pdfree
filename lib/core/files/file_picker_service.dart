import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['pdf']);
    return file?.path;
  }
}

final filePickerServiceProvider = Provider<FilePickerService>((ref) => const SystemFilePickerService());
