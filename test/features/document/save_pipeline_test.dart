import 'dart:io';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/models/page_overlay.dart';
import 'package:pdfree/core/pdf/pdf_engine.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/core/storage/key_value_store.dart';
import 'package:pdfree/features/document/application/document_controller.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../helpers/pdf_fixtures.dart';

/// Uçtan uca: GERÇEK PDFium ile aç → düzenle → orijinalin üzerine kaydet → yeniden aç.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('pdfree_pipeline_');
    Pdfrx.cacheDirectoryPath = dir.path;
    await pdfrxFlutterInitialize();
  });
  tearDownAll(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows'ta kapanmakta olan dosya tutamaçları silmeyi geciktirebilir.
    }
  });

  Future<String?> noPassword(PasswordRequest _) async => null;

  /// Satır kaydırmalarından bağımsız karşılaştırma için boşlukları sadeleştir.
  String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ');

  test('sil + döndür + metin + vurgulama → kaydet → kaydedilen dosya doğru', () async {
    final path = await writeTestPdf(dir, name: 'uctan_uca.pdf', pageCount: 3);
    final container = ProviderContainer.test(
      overrides: [keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore())],
    );
    final controller = container.read(documentControllerProvider.notifier);
    DocumentState state() => container.read(documentControllerProvider);

    expect(await controller.open(path, promptPassword: noPassword), isNull);
    final pages = state().session!.pages;

    controller.deletePages({pages[1].id}); // 2. sayfayı sil
    controller.rotatePages({pages[2].id}, 1); // 3. sayfayı 90° döndür
    controller.upsertOverlay(
      pages[0].id,
      const TextBoxOverlay(
        id: 't',
        rect: Rect.fromLTWH(40, 40, 300, 30),
        text: 'Onaylandı – Şükrü Işık',
        fontSize: 14,
        color: 0xFF000000,
      ),
    );
    controller.upsertOverlay(
      pages[0].id,
      const MarkupOverlay(
        id: 'h',
        kind: MarkupKind.highlight,
        lines: [MarkupLine(Rect.fromLTWH(40, 100, 200, 14))],
        color: 0xFFFFEB3B,
      ),
    );
    expect(state().isDirty, isTrue);

    expect(await controller.saveOverwrite(), isNull);
    expect(state().isDirty, isFalse);
    expect(state().session!.pageCount, 2);

    // Diskteki dosyayı bağımsız olarak doğrula.
    final check = PdfrxPdfEngine();
    final saved = await check.open(path, promptPassword: noPassword);
    final doc = check.documentOf(saved.id)!;
    await doc.loadPagesProgressively();
    expect(doc.pages, hasLength(2));
    expect(doc.pages[1].rotation, PdfPageRotation.clockwise90);
    final text = await doc.pages[0].loadStructuredText(ensureLoaded: true);
    expect(squash(text.fullText), contains('Onaylandı – Şükrü Işık'));
    expect(String.fromCharCodes(File(path).readAsBytesSync()), contains('Highlight'));
    await check.closeAll();

    // Klasörde geçici dosya kalmamalı.
    expect(dir.listSync().where((e) => e.path.endsWith('.tmp')), isEmpty);
    await container.read(pdfrxEngineProvider).closeAll();
    container.dispose();
  });
}
