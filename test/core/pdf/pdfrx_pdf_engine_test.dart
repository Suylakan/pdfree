import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/pdf_engine.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../helpers/pdf_fixtures.dart';

/// Gerçek PDFium ile uçtan uca test (sahte motor değil).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('pdfree_engine_');
    // Testte path_provider yok; önbellek klasörünü elle veriyoruz.
    Pdfrx.cacheDirectoryPath = dir.path;
    await pdfrxFlutterInitialize();
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  Future<String?> noPassword(PasswordRequest _) async => null;

  test('gerçek PDF açılır, sayfa sayısı ve boyut doğru okunur, kapatılır', () async {
    final path = await writeTestPdf(dir, name: 'gercek.pdf', pageCount: 4);
    final engine = PdfrxPdfEngine();

    final source = await engine.open(path, promptPassword: noPassword);

    expect(source.pageCount, 4);
    expect(source.fileName, 'gercek.pdf');
    expect(source.isEncrypted, isFalse);
    expect(source.fileSize, File(path).lengthSync());
    expect(engine.documentOf(source.id), isNotNull);

    await engine.close(source.id);
    expect(engine.documentOf(source.id), isNull);
  });

  test('kaynak sayfa nesnesi yenilenince görünüm eski yer tutucuyu değil güncel sayfayı gösterir', () async {
    final path = await writeTestPdf(dir, name: 'gorunum.pdf');
    final engine = PdfrxPdfEngine();
    addTearDown(engine.closeAll);
    final source = await engine.open(path, promptPassword: noPassword);
    final doc = engine.documentOf(source.id)!;
    await engine.createView('v');
    // İlk tarif görünümde de 1. sırada: pdfrx onu sarmadan, kaynak nesnesiyle gösterir.
    final specs = <PageSpec>[
      (sourceId: source.id, sourceIndex: 0, quarterTurns: 0),
      (sourceId: source.id, sourceIndex: 2, quarterTurns: 1),
    ];
    List<PdfPage> shown() => engine.viewDocument('v')!.pages;

    engine.updateView('v', specs);
    final before = shown()[0];
    engine.updateView('v', specs);
    expect(identical(shown()[0], before), isTrue, reason: 'değişmeyen sayfa aynı nesne kalır');

    // İlerlemeli yüklemedeki gibi kaynak sayfa nesneleri yenileriyle değişir.
    await doc.loadPagesProgressively();
    await doc.reloadPages();
    expect(identical(doc.pages[0], before), isFalse);
    engine.updateView('v', specs);
    expect(identical(shown()[0], doc.pages[0]), isTrue, reason: 'önbellek yenilendi');
    expect(shown()[1].rotation, PdfPageRotation.clockwise90);
  });

  test('aynı dosya iki kez açılabilir; kimlikler farklıdır', () async {
    final path = await writeTestPdf(dir, name: 'iki.pdf');
    final engine = PdfrxPdfEngine();
    final a = await engine.open(path, promptPassword: noPassword);
    final b = await engine.open(path, promptPassword: noPassword);
    expect(a.id, isNot(b.id));
    await engine.closeAll();
  });
}
