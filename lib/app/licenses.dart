import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// pdfrx, PDFium'un lisans metnini uygulamaya eklemiyor; gömülü font, ONNX Runtime ve OCR
/// modellerininki de paket lisansı değil. Bu yüzden biz ekliyoruz.
/// Metinler `assets/licenses/` altında tutulur ve "Lisanslar" sayfasında görünür.
void registerBundledLicenses() {
  LicenseRegistry.addLicense(() async* {
    final pdfium = await rootBundle.loadString('assets/licenses/pdfium.txt');
    yield LicenseEntryWithLineBreaks(const ['PDFium'], pdfium);
    // PDFium'un içine derlenmiş kitaplıklar (OpenJPEG, Little CMS, FreeType…)
    final pdfiumNotices = await rootBundle.loadString('assets/licenses/pdfium_third_party_notices.txt');
    yield LicenseEntryWithLineBreaks(const ['PDFium'], pdfiumNotices);
    final noto = await rootBundle.loadString('assets/licenses/noto_sans_ofl.txt');
    yield LicenseEntryWithLineBreaks(const ['Noto Sans'], noto);
    // OCR: ONNX Runtime (yerel kitaplık) ve PaddleOCR modelleri
    final ort = await rootBundle.loadString('assets/licenses/onnxruntime_mit.txt');
    yield LicenseEntryWithLineBreaks(const ['ONNX Runtime'], ort);
    try {
      // ONNX Runtime'ın içine derlenmiş kitaplıkların bildirimleri (tool/fetch_onnxruntime.py getirir).
      final notices = await rootBundle.loadString('assets/licenses/onnxruntime_third_party_notices.txt');
      yield LicenseEntryWithLineBreaks(const ['ONNX Runtime'], notices);
    } catch (_) {}
    final paddle = await rootBundle.loadString('assets/licenses/paddleocr_apache2.txt');
    yield LicenseEntryWithLineBreaks(const ['PaddleOCR'], paddle);
  });
}
