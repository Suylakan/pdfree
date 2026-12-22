import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfree/core/files/safe_file_writer.dart';
import 'package:pdfree/core/pdf/export/export_plan.dart';
import 'package:pdfree/core/pdf/pdf_engine.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../helpers/pdf_fixtures.dart';

/// Dışa aktarmanın GERÇEK PDFium ile uçtan uca testi:
/// sayfa sıralama + döndürme + birleştirme + tüm içerik türleri.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late PdfrxPdfEngine engine;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('pdfree_export_');
    Pdfrx.cacheDirectoryPath = dir.path;
    await pdfrxFlutterInitialize();
  });
  tearDownAll(() => dir.deleteSync(recursive: true));
  setUp(() => engine = PdfrxPdfEngine());
  tearDown(() => engine.closeAll());

  Future<String?> noPassword(PasswordRequest _) async => null;

  test('sayfalar yeniden sıralanır, döndürülür, başka dosyadan eklenir; orijinal değişmez', () async {
    final pathA = await writeTestPdf(dir, name: 'a.pdf', pageCount: 3);
    final pathB = await writeTestPdf(dir, name: 'b.pdf', pageCount: 2);
    final originalA = File(pathA).readAsBytesSync();
    final a = await engine.open(pathA, promptPassword: noPassword);
    final b = await engine.open(pathB, promptPassword: noPassword);

    final plan = ExportPlan(
      pages: [
        ExportPage(sourceId: a.id, sourceIndex: 2, quarterTurns: 1),
        ExportPage(sourceId: a.id, sourceIndex: 0),
        ExportPage(sourceId: b.id, sourceIndex: 1, quarterTurns: 2),
      ],
    );
    final out = '${dir.path}/sirali.pdf';
    await SafeFileWriter.commit(await engine.exportToTemp(plan, nearPath: out), out);

    final result = await engine.open(out, promptPassword: noPassword);
    expect(result.pageCount, 3);
    final doc = engine.documentOf(result.id)!;
    await doc.loadPagesProgressively();
    expect(doc.pages[0].rotation, PdfPageRotation.clockwise90);
    expect(doc.pages[1].rotation, PdfPageRotation.none);
    expect(doc.pages[2].rotation, PdfPageRotation.clockwise180);
    // Sayfa içerikleri doğru kaynaktan gelmiş mi? (Metin: "Page N")
    expect((await doc.pages[0].loadStructuredText(ensureLoaded: true)).fullText, contains('Page 3'));
    expect((await doc.pages[1].loadStructuredText(ensureLoaded: true)).fullText, contains('Page 1'));
    // 180° döndürülmüş sayfada metin çıkarma sırası tersine döner ("2 Page"); içerik aynıdır.
    final rotatedText = (await doc.pages[2].loadStructuredText(ensureLoaded: true)).fullText;
    expect(rotatedText, allOf(contains('Page'), contains('2')));

    expect(File(pathA).readAsBytesSync(), originalA, reason: 'orijinal dosyaya dokunulmamalı');
  });

  test('tüm içerik türleri PDF\'e yazılır; Türkçe metin gömülü fontla okunabilir', () async {
    final path = await writeTestPdf(dir, name: 'icerik.pdf', pageCount: 1);
    final source = await engine.open(path, promptPassword: noPassword);
    final font = File('assets/fonts/NotoSans-Regular.ttf').readAsBytesSync();

    // 2x2 BGRA resim ve küçük bir JPEG
    final bgra = Uint8List.fromList(List.filled(2 * 2 * 4, 200));
    final jpeg = Uint8List.fromList(img.encodeJpg(img.Image(width: 8, height: 8)..clear(img.ColorRgb8(10, 120, 200))));

    const turkish = 'Merhaba ğüşıöç İŞĞ';
    final plan = ExportPlan(
      fontBytes: font,
      pages: [
        ExportPage(
          sourceId: source.id,
          sourceIndex: 0,
          ops: [
            const MarkupOp(kind: MarkupKind.highlight, lines: [MarkupLine(Rect.fromLTWH(50, 50, 120, 14))], color: 0xFFFFEB3B),
            const MarkupOp(kind: MarkupKind.underline, lines: [MarkupLine(Rect.fromLTWH(50, 80, 120, 14))], color: 0xFF2196F3),
            const InkOp(
              strokes: [
                [Offset(60, 200), Offset(90, 220), Offset(120, 200)],
              ],
              color: 0xFFE53935,
              width: 2,
            ),
            const NoteOp(rect: Rect.fromLTWH(300, 60, 22, 22), text: 'Not: kontrol edilecek', color: 0xFFFFC107),
            const TextOp(
              lines: [TextLineOp(text: turkish, origin: Offset(60, 300), xAxis: Offset(61, 300), yAxis: Offset(60, 299))],
              fontSize: 14,
              color: 0xFF000000,
            ),
            ImageOp(
              origin: const Offset(60, 420),
              xCorner: const Offset(100, 420),
              yCorner: const Offset(60, 380),
              bytes: bgra,
              isJpeg: false,
              pixelWidth: 2,
              pixelHeight: 2,
            ),
            ImageOp(
              origin: const Offset(120, 420),
              xCorner: const Offset(160, 420),
              yCorner: const Offset(120, 380),
              bytes: jpeg,
              isJpeg: true,
              pixelWidth: 8,
              pixelHeight: 8,
            ),
            const PathOp(
              strokes: [
                [Offset(200, 500), Offset(260, 520), Offset(320, 500)],
              ],
              color: 0xFF0D47A1,
              width: 1.5,
            ),
          ],
        ),
      ],
    );

    final out = '${dir.path}/icerikli.pdf';
    await SafeFileWriter.commit(await engine.exportToTemp(plan, nearPath: out), out);

    // Açıklamalar dosyada mı? (PDFium sözlükleri sıkıştırmadan yazar)
    final raw = String.fromCharCodes(File(out).readAsBytesSync());
    for (final subtype in ['Highlight', 'Underline', 'Ink', '/Text']) {
      expect(raw, contains(subtype), reason: '$subtype açıklaması yazılmalı');
    }
    expect(raw, contains('DCTDecode'), reason: 'JPEG yeniden sıkıştırılmadan gömülmeli');

    // Türkçe metin sayfa metni olarak geri okunabiliyor mu?
    final result = await engine.open(out, promptPassword: noPassword);
    final text = await engine.documentOf(result.id)!.pages[0].loadStructuredText(ensureLoaded: true);
    expect(text.fullText, contains(turkish));
  });

  test('görünüm belgesi sayfa listesini anında yansıtır', () async {
    final path = await writeTestPdf(dir, name: 'gorunum.pdf', pageCount: 3);
    final s = await engine.open(path, promptPassword: noPassword);
    await engine.createView('v1');
    engine.updateView('v1', [
      (sourceId: s.id, sourceIndex: 2, quarterTurns: 0),
      (sourceId: s.id, sourceIndex: 0, quarterTurns: 1),
    ]);
    final view = engine.viewDocument('v1')!;
    expect(view.pages, hasLength(2));
    expect(view.pages[1].rotation, PdfPageRotation.clockwise90);
    await engine.disposeView('v1');
    expect(engine.viewDocument('v1'), isNull);
  });
}
