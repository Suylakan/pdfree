import 'dart:convert';
import 'dart:io';

import '../errors/app_failure.dart';

/// PDF açmadan önce hızlı ön kontrol.
///
/// PDFium bazı platformlarda (özellikle Windows) bozuk/PDF olmayan dosyayı
/// "şifre hatası" gibi raporlayabiliyor. Bu kontrol sayesinde kullanıcıya
/// yanlış yere şifre sorulmaz.
class PdfFileValidator {
  const PdfFileValidator();

  /// PDF standardı, `%PDF-` imzasının ilk 1024 bayt içinde olmasına izin verir.
  static const int headerSearchWindow = 1024;

  static final List<int> _signature = ascii.encode('%PDF-');

  /// Dosya yoksa [FileNotFoundFailure], PDF değilse [NotAPdfFailure] fırlatır.
  Future<void> ensureReadablePdf(String path) async {
    final file = File(path);
    if (!await file.exists()) throw FileNotFoundFailure(path);

    final raf = await file.open();
    try {
      final head = await raf.read(headerSearchWindow);
      if (!containsPdfSignature(head)) throw NotAPdfFailure(path);
    } finally {
      await raf.close();
    }
  }

  /// [bytes] içinde `%PDF-` imzası var mı?
  static bool containsPdfSignature(List<int> bytes) {
    final last = bytes.length - _signature.length;
    outer:
    for (var i = 0; i <= last; i++) {
      for (var j = 0; j < _signature.length; j++) {
        if (bytes[i + j] != _signature[j]) continue outer;
      }
      return true;
    }
    return false;
  }

  /// Uzantı kontrolü (sürükle-bırak gibi hızlı filtreler için).
  static bool hasPdfExtension(String path) => path.toLowerCase().endsWith('.pdf');
}
