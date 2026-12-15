import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app/app.dart';
import 'app/licenses.dart';
import 'core/files/temp_cleanup.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // PDFium motorunu (pdfrx) başlat. Ağ erişimi yok; tüm işlemler cihazda.
  await pdfrxFlutterInitialize();

  // PDFium gibi paket dışı lisans metinlerini "Lisanslar" sayfasına ekle.
  registerBundledLicenses();

  // Önceki çalıştırmadan yarıda kalmış geçici klasörleri arka planda temizle.
  unawaited(cleanStaleTempDirs());
  unawaited(discardLostCameraCaptures());

  runApp(const ProviderScope(child: PdfreeApp()));
}
