import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdfree/l10n/app_localizations.dart';

/// Sistem pencereleri yerine: klasör seçimi [directory]'yi döndürür, "kaydet"
/// pencereleri dosyayı [directory] altına önerilen adla yazar.
class FakeSavePicker extends FilePickerPlatform {
  FakeSavePicker(this.directory);

  final Directory directory;

  /// Kaydedilen dosyalar: (ad, MIME türü).
  final List<(String, String)> saved = [];
  int directoryRequests = 0;

  /// `true` ise kullanıcı her pencerede "İptal"e basar.
  bool cancel = false;

  @override
  Future<Uri?> pickDirectory({
    String? dialogTitle,
    String? initialDirectory,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    directoryRequests++;
    return cancel ? null : Uri.directory(directory.path);
  }

  @override
  bool get supportsSaveFileFromStream => true;

  @override
  Future<Uri?> saveFileFromStream({
    required String fileName,
    required Stream<Uint8List> data,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (cancel) return null;
    final file = File(p.join(directory.path, fileName));
    final sink = file.openWrite();
    await sink.addStream(data);
    await sink.close();
    saved.add((fileName, mimeType));
    return file.uri;
  }
}

/// Düğmeye basınca [action]'ı çalıştıran, Türkçe arayüzlü test ekranı.
class FlowHost extends StatelessWidget {
  const FlowHost({super.key, required this.container, required this.action, required this.onStarted});

  final ProviderContainer container;
  final Future<void> Function(WidgetRef ref, BuildContext context) action;
  final void Function(Future<void> running) onStarted;

  @override
  Widget build(BuildContext context) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('tr'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => Center(
              child: FilledButton(onPressed: () => onStarted(action(ref, context)), child: const Text('başlat')),
            ),
          ),
        ),
      ),
    );
  }
}

/// Gerçek G/Ç (dosya, isolate, PDFium) ile sahte zamanlı widget testini birlikte
/// ilerletir: [condition] sağlanana kadar gerçek zamanda bekler ve kareyi çizer.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 60),
}) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > timeout) fail('Zaman aşımı: koşul sağlanmadı');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// [future] bitene kadar ilerletir; hata verdiyse testi başarısız kılar.
Future<void> pumpUntilDone(WidgetTester tester, Future<void> future) async {
  var done = false;
  Object? error;
  future.then((_) => done = true, onError: (Object e) {
    error = e;
    done = true;
  });
  await pumpUntil(tester, () => done);
  if (error != null) fail('Akış hata verdi: $error');
}

/// Bilgi mesajlarının (SnackBar) zamanlayıcıları bitsin.
Future<void> drainSnackBars(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}
