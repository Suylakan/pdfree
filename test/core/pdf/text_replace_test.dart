import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' show PdfColor, PdfPageFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfree/core/files/safe_file_writer.dart';
import 'package:pdfree/core/pdf/font_rename.dart';
import 'package:pdfree/core/pdf/export/export_plan.dart';
import 'package:pdfree/core/pdf/models/source_document.dart';
import 'package:pdfree/core/pdf/pdf_engine.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/core/pdf/text_lines.dart';
import 'package:pdfree/features/document/application/export_plan_builder.dart';
import 'package:pdfrx/pdfrx.dart';

/// Gerçek satır metin düzenleme: PDFium ile oku → düzenle → kaydet → yeniden aç.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late Uint8List noto;
  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('pdfree_text_edit_');
    Pdfrx.cacheDirectoryPath = dir.path;
    await pdfrxFlutterInitialize();
    noto = (await rootBundle.load(kTextBoxFontAsset)).buffer.asUint8List();
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  /// Üç satır: standart Helvetica (gömülmez), gömülü alt küme Noto Sans, karışık biçim.
  Future<String> sample() async {
    final notoFont = pw.Font.ttf(ByteData.sublistView(noto));
    final doc = pw.Document()
      ..addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Stack(
            children: [
              pw.Positioned(
                left: 72,
                top: 100,
                child: pw.Text('Invoice total 2025', style: pw.TextStyle(font: pw.Font.helvetica(), fontSize: 20)),
              ),
              pw.Positioned(
                left: 72,
                top: 200,
                child: pw.Text(
                  'Merhaba dünya',
                  style: pw.TextStyle(font: notoFont, fontSize: 16, color: PdfColor.fromInt(0xFF1E88E5)),
                ),
              ),
              pw.Positioned(
                left: 72,
                top: 300,
                child: pw.RichText(
                  text: pw.TextSpan(
                    style: pw.TextStyle(font: pw.Font.helvetica(), fontSize: 14),
                    children: [
                      const pw.TextSpan(text: 'Normal '),
                      pw.TextSpan(text: 'bold', style: pw.TextStyle(font: pw.Font.helveticaBold())),
                      const pw.TextSpan(text: ' tail'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    final path = '${dir.path}/sample.pdf';
    await File(path).writeAsBytes(await doc.save());
    return path;
  }

  Future<(PdfrxPdfEngine, SourceDocument, List<PdfTextLine>)> open(String path) async {
    final engine = PdfrxPdfEngine();
    addTearDown(engine.closeAll);
    final source = await engine.open(path, promptPassword: (_) async => null);
    final objects = await engine.readTextObjects(source.id, 0);
    return (engine, source, groupTextLines(objects));
  }

  Future<String> save(PdfrxPdfEngine engine, SourceDocument source, Map<PdfTextLine, String> edits, String name) async {
    final plan = ExportPlan(
      baseSourceId: source.id,
      fontBytes: noto,
      pages: [
        ExportPage(
          sourceId: source.id,
          sourceIndex: 0,
          ops: [
            for (final MapEntry(key: line, value: text) in edits.entries)
              ReplaceTextOp(lines: [ReplaceLineOp(objects: line.objects, originalText: line.text, newText: text)]),
          ],
        ),
      ],
    );
    final out = '${dir.path}/$name';
    await SafeFileWriter.commit(await engine.exportToTemp(plan, nearPath: out), out);
    return out;
  }

  test('satırlar ve özellikleri doğru okunur', () async {
    final (_, _, lines) = await open(await sample());
    expect(lines.map((l) => l.text), ['Invoice total 2025', 'Merhaba dünya', 'Normal bold tail']);
    final invoice = lines[0];
    expect(invoice.first.fontSize, closeTo(20, 0.01));
    expect(invoice.first.origin.dx, closeTo(72, 0.5));
    expect(invoice.first.direction, const Offset(1, 0));
    expect(invoice.first.fontName, 'Helvetica');
    expect(lines[1].first.color, 0xFF1E88E5);
    expect(lines[2].runs, hasLength(3), reason: 'normal / kalın / normal');
    expect(lines[2].objects[1].bold, isTrue);
  });

  test('düzenle → kaydet → yeni metin aynı konumda, eskisi yok; diğer satırlar korunur', () async {
    final path = await sample();
    final (engine, source, lines) = await open(path);
    final out = await save(engine, source, {
      lines[0]: 'Invoice total 2026',
      lines[1]: 'Merhabaa dünya', // tüm harfler sayfada var → özgün (gömülü) font
      lines[2]: 'Normal BOLD tail', // yalnızca kalın grup yeniden yazılır
    }, 'edited.pdf');

    final (_, _, after) = await open(out);
    expect(after.map((l) => l.text), ['Invoice total 2026', 'Merhabaa dünya', 'Normal BOLD tail']);
    // Konum, boyut, renk ve font korunur.
    expect(after[0].first.origin.dx, closeTo(lines[0].first.origin.dx, 0.5));
    expect(after[0].first.origin.dy, closeTo(lines[0].first.origin.dy, 0.5));
    expect(after[0].first.fontSize, closeTo(20, 0.01));
    expect(after[0].first.fontName, 'Helvetica');
    expect(after[1].first.color, 0xFF1E88E5);
    expect(after[1].first.fontName, lines[1].first.fontName, reason: 'harfler alt kümede var: özgün font');
    // Karışık satırda kalın biçim korunur, sonraki grup genişlik farkı kadar kayar.
    final mixed = after[2];
    expect(mixed.runs, hasLength(3));
    expect(mixed.objects.first.text, 'Normal', reason: 'PDFium\'un eklediği boşluk nesnenin metni değildir');
    expect(mixed.objects[1].fontName, 'Helvetica-Bold');
    expect(mixed.objects.last.origin.dx, greaterThan(lines[2].objects.last.origin.dx));

    // Sayfa metni (arama / kopyalama) da güncel.
    final doc = await PdfDocument.openFile(out);
    final text = (await doc.pages.first.loadStructuredText(ensureLoaded: true)).fullText;
    await doc.dispose();
    expect(text, isNot(contains('2025')));
    expect(text, contains('Invoice total 2026'));
  });

  test('boşluk glifi olmayan alt küme font: kelimeler aralıkla ayrılır, kutu çizilmez', () async {
    final (engine, source, lines) = await open(await sample());
    final out = await save(engine, source, {lines[1]: 'dünya dünya Merhaba'}, 'nospace.pdf');
    final (_, _, after) = await open(out);
    final line = after.firstWhere((l) => l.text.contains('Merhaba'));
    expect(line.text, 'dünya dünya Merhaba');
    expect(line.objects.map((o) => o.fontName).toSet(), {lines[1].first.fontName}, reason: 'özgün font yeterli');
  });

  test('alt kümede olmayan harfler: gömülü Noto Sans yedeğine geçilir', () async {
    final path = await sample();
    final (engine, source, lines) = await open(path);
    final out = await save(engine, source, {lines[1]: 'Merhaba güzel İstanbul', lines[0]: 'Fatura toplamı: 2026 ₺'}, 'fallback.pdf');
    final (_, _, after) = await open(out);
    expect(after.map((l) => l.text), containsAll(['Merhaba güzel İstanbul', 'Fatura toplamı: 2026 ₺']));
    final turkish = after.firstWhere((l) => l.text.startsWith('Fatura'));
    expect(turkish.first.fontName, kEmbeddedFontName, reason: 'Helvetica WinAnsi ı / ₺ içermez');
    expect(turkish.first.origin.dx, closeTo(72, 0.5));
    expect(turkish.first.fontSize, closeTo(20, 0.01));
    final merhaba = after.firstWhere((l) => l.text.startsWith('Merhaba'));
    // Dokunulmayan kelime özgün fontuyla kalır, yalnızca değişen kısım yedek fonta geçer.
    expect(merhaba.first.fontName, lines[1].first.fontName);
    expect(merhaba.objects.last.fontName, kEmbeddedFontName);

    // Gerçekten çiziliyor mu? (Belgede "NotoSans-Regular" adlı ALT KÜME font varken PDFium
    // fontları ada göre eşleyip yanlış glifler çiziyordu.) Satır bandında mürekkep oranı.
    final doc = await PdfDocument.openFile(out);
    final page = doc.pages.first;
    final w = page.width.round();
    final h = page.height.round();
    final image = (await page.render(width: w, height: h, fullWidth: w.toDouble(), fullHeight: h.toDouble(), backgroundColor: 0xFFFFFFFF))!;
    double inkRatio(Rect r) {
      var inked = 0;
      var columns = 0;
      for (var x = r.left.floor(); x < r.right.ceil(); x++) {
        columns++;
        for (var y = r.top.floor(); y < r.bottom.ceil(); y++) {
          final i = (y * w + x) * 4;
          if (image.pixels[i] < 128 || image.pixels[i + 1] < 128 || image.pixels[i + 2] < 128) {
            inked++;
            break;
          }
        }
      }
      return inked / columns;
    }

    expect(inkRatio(turkish.bounds), greaterThan(0.45));
    expect(inkRatio(merhaba.bounds), greaterThan(0.45));
    image.dispose();
    await doc.dispose();
  });

  test('fontun PostScript adı uzunluk korunarak değişir', () {
    final renamed = renamePostScriptName(noto, kEmbeddedFontName);
    expect(renamed.length, noto.length);
    List<int> utf16(String s) => [for (final u in s.codeUnits) ...[0, u]];
    bool contains(List<int> hay, List<int> needle) {
      outer:
      for (var i = 0; i + needle.length <= hay.length; i++) {
        for (var k = 0; k < needle.length; k++) {
          if (hay[i + k] != needle[k]) continue outer;
        }
        return true;
      }
      return false;
    }

    expect(contains(noto, utf16('NotoSans-Regular')), isTrue);
    expect(contains(renamed, utf16(kEmbeddedFontName)), isTrue);
    expect(renamePostScriptName(Uint8List(4), 'X'), hasLength(4), reason: 'tanınmayan veri aynen döner');
  });

  test('satırı silmek ve değişmeyen metin', () async {
    final path = await sample();
    final (engine, source, lines) = await open(path);
    final out = await save(engine, source, {lines[0]: '', lines[1]: 'Merhaba dünya'}, 'deleted.pdf');
    final (_, _, after) = await open(out);
    expect(after.map((l) => l.text), ['Merhaba dünya', 'Normal bold tail']);
  });

  test('dosya değiştiyse (nesne bulunamazsa) kaydetme reddedilir', () async {
    final path = await sample();
    final (engine, source, lines) = await open(path);
    final wrong = buildTextLine([
      for (final o in lines[0].objects)
        PdfTextObject(
          index: o.index,
          text: '${o.text}X',
          bounds: o.bounds,
          origin: o.origin,
          direction: o.direction,
          fontSize: o.fontSize,
          fontKey: o.fontKey,
          fontName: o.fontName,
          color: o.color,
          renderMode: o.renderMode,
        ),
    ]);
    await expectLater(save(engine, source, {wrong: 'yeni'}, 'mismatch.pdf'), throwsA(isA<TextEditMismatchException>()));
  });
}
