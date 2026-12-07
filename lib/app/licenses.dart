import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// pdfrx, PDFium'un lisans metnini uygulamaya eklemiyor; bu yüzden biz ekliyoruz.
/// Metinler `assets/licenses/` altında tutulur ve "Lisanslar" sayfasında görünür.
void registerBundledLicenses() {
  LicenseRegistry.addLicense(() async* {
    final pdfium = await rootBundle.loadString('assets/licenses/pdfium.txt');
    yield LicenseEntryWithLineBreaks(const ['PDFium'], pdfium);
    final noto = await rootBundle.loadString('assets/licenses/noto_sans_ofl.txt');
    yield LicenseEntryWithLineBreaks(const ['Noto Sans'], noto);
  });
}
