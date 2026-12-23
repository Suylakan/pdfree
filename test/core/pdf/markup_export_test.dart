import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' as pdf;
import 'package:pdfree/core/files/safe_file_writer.dart';
import 'package:pdfree/core/pdf/export/export_plan.dart';
import 'package:pdfree/core/pdf/models/page_overlay.dart';
import 'package:pdfree/core/pdf/pdfrx/page_text_rects.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/features/annotate/application/text_snapping.dart';
import 'package:pdfree/features/document/application/export_plan_builder.dart';
import 'package:pdfrx/pdfrx.dart';

/// Altı / üstü çizgileri kaydedilen dosyada METNİN yönünü izler (gerçek PDFium çizimiyle).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('pdfree_markup_');
    Pdfrx.cacheDirectoryPath = dir.path;
    await pdfrxFlutterInitialize();
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  /// Kaydedilen sayfada belirgin mavi piksellerin kapladığı alan (punto).
  Future<Rect> blueArea(PdfPage page) async {
    const k = 4.0;
    final w = page.width * k, h = page.height * k;
    final image = (await page.render(fullWidth: w, fullHeight: h, backgroundColor: 0xFFFFFFFF))!;
    final px = image.pixels; // BGRA
    var l = double.infinity, t = double.infinity, r = -1.0, b = -1.0;
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final i = (y * image.width + x) * 4;
        if (px[i] > 200 && px[i + 1] < 120 && px[i + 2] < 120) {
          l = math.min(l, x.toDouble());
          t = math.min(t, y.toDouble());
          r = math.max(r, x + 1);
          b = math.max(b, y + 1);
        }
      }
    }
    image.dispose();
    return Rect.fromLTRB(l / k, t / k, r / k, b / k);
  }

  Future<Rect> exported(MarkupKind kind, MarkupLine line) async {
    final engine = PdfrxPdfEngine();
    addTearDown(engine.closeAll);
    final plan = ExportPlan(
      pages: [
        ExportPage.blank(const Size(300, 300), ops: [MarkupOp(kind: kind, lines: [line], color: 0xFF0000FF)]),
      ],
    );
    final out = '${dir.path}/${kind.name}_${line.quarterTurns}.pdf';
    await SafeFileWriter.commit(await engine.exportToTemp(plan, nearPath: out), out);
    final doc = await PdfDocument.openFile(out);
    addTearDown(doc.dispose);
    return blueArea(doc.pages.single);
  }

  const vertical = Rect.fromLTWH(100, 50, 20, 200);
  const flat = Rect.fromLTWH(50, 100, 200, 20);
  final thickness = const MarkupLine(flat).strokeWidth;

  for (final (turns, rect, line) in [
    (0, flat, Rect.fromLTRB(50, 120 - thickness, 250, 120)),
    (1, vertical, Rect.fromLTRB(100, 50, 100 + thickness, 250)),
    (2, flat, Rect.fromLTRB(50, 100, 250, 100 + thickness)),
    (3, vertical, Rect.fromLTRB(120 - thickness, 50, 120, 250)),
  ]) {
    test('altı çizgi, $turns çeyrek dönük metnin altında', () async {
      final area = await exported(MarkupKind.underline, MarkupLine(rect, quarterTurns: turns));
      for (final (got, want) in [
        (area.left, line.left),
        (area.top, line.top),
        (area.right, line.right),
        (area.bottom, line.bottom),
      ]) {
        expect(got, closeTo(want, 0.6), reason: '$area / $line');
      }
    });
  }

  test('üstü çizgi dikey metnin ortasından geçer', () async {
    final area = await exported(MarkupKind.strikeout, const MarkupLine(vertical, quarterTurns: 3));
    expect(area.center.dx, closeTo(110, 0.5));
    expect(area.width, lessThan(3));
    expect(area.height, closeTo(200, 1));
  });

  /// Verilen satırları (Helvetica [size], satır aralığı 1,2 × punto) sayfaya [turns] çeyrek
  /// dönük yazar ve PDFium'un okuduğu karakterleri döndürür. [pageRotation]: sayfanın /Rotate'i.
  Future<List<MarkupChar>> readChars(List<String> lines, int turns, {double size = 10, int pageRotation = 0}) async {
    final source = pdf.PdfDocument();
    final page = pdf.PdfPage(
      source,
      pageFormat: const pdf.PdfPageFormat(300, 300),
      rotate: pdf.PdfPageRotation.values[pageRotation],
    );
    final font = pdf.PdfFont.helvetica(source);
    final g = page.getGraphics()
      ..setTransform(
        Matrix4.identity()
          ..translateByDouble(150, 150, 0, 1)
          ..rotateZ(-turns * math.pi / 2),
      );
    for (final (i, line) in lines.indexed) {
      g.drawString(font, size, line, -60, 40 - i * size * 1.2);
    }
    final path = '${dir.path}/okuma_${lines.join('_').hashCode}_${turns}_$pageRotation.pdf';
    await File(path).writeAsBytes(await source.save());
    final engine = PdfrxPdfEngine();
    addTearDown(engine.closeAll);
    final opened = await engine.open(path, promptPassword: (_) async => null);
    final view = engine.documentOf(opened.id)!.pages.single;
    final text = await view.loadStructuredText(ensureLoaded: true);
    final directions = await engine.readGlyphDirections(opened.id, 0);
    expect(directions.turns, hasLength(lines.join().replaceAll(' ', '').length));
    return directedCharsInPageSpace(text, view, directions);
  }

  for (final turns in [0, 1, 2, 3]) {
    for (final pageRotation in [0, 1]) {
      test('gerçek metin $turns çeyrek, sayfa $pageRotation çeyrek dönük: her satır tek parça, doğru yönde', () async {
        // Kısa satırdan alttakine geçiş ("Ad" → "Soyad", "Il" → "Ilce") yön sanılmamalı; tek
        // rakamlık sütun da yatay kalmalı.
        for (final lines in [
          ['Ad', 'Soyad'],
          ['Il', 'Ilce'],
          ['12', '15', '90'],
          ['5', '3', '1', '2'],
          ['Uzun bir satir', 've', 'Yeni paragraf basi'],
        ]) {
          final chars = await readChars(lines, turns, pageRotation: pageRotation);
          final glyphs = chars.where((c) => c.rect.width > 0.01 && c.rect.height > 0.01).toList();
          final marked = markupLinesForDrag(chars, glyphs.first.rect.center, glyphs.last.rect.center);
          expect(marked, hasLength(lines.length), reason: '$lines: $marked');
          expect({for (final line in marked) line.quarterTurns}, {turns}, reason: '$lines');
        }
      });
    }
  }

  /// Dosyayı açar ve ilk sayfanın yönlü karakterlerini okur. [beforeRead]: açıldıktan sonra.
  Future<List<MarkupChar>> openChars(String path, {Future<void> Function()? beforeRead}) async {
    final engine = PdfrxPdfEngine();
    addTearDown(engine.closeAll);
    final opened = await engine.open(path, promptPassword: (_) async => null);
    final page = engine.documentOf(opened.id)!.pages.single;
    final text = await page.loadStructuredText(ensureLoaded: true);
    await beforeRead?.call();
    return directedCharsInPageSpace(text, page, await engine.readGlyphDirections(opened.id, 0));
  }

  for (final turns in [0, 1, 2, 3]) {
    test('$turns çeyrek dönük OCR satırında (/ActualText) tek altı çizgi, sürüklenen kelime kadar', () async {
      const corners = [Offset(60, 140), Offset(240, 140), Offset(240, 160), Offset(60, 160)];
      final line = OcrTextLine('Sıcaklık ≥ 40 → uyarı ✓', [
        for (final c in corners) _turnAround(c, const Offset(150, 150), turns),
      ]);
      final engine = PdfrxPdfEngine();
      addTearDown(engine.closeAll);
      final plan = ExportPlan(
        fontBytes: (await rootBundle.load(kTextBoxFontAsset)).buffer.asUint8List(),
        pages: [
          ExportPage.blank(const Size(300, 300), ops: [ExportPlanBuilder.invisibleTextOp([line])]),
        ],
      );
      final out = '${dir.path}/actual_$turns.pdf';
      await SafeFileWriter.commit(await engine.exportToTemp(plan, nearPath: out), out);

      final chars = await openChars(out);
      Offset at(double x) => _turnAround(Offset(x, 150), const Offset(150, 150), turns);
      final whole = markupLinesForDrag(chars, at(61), at(239)).single;
      expect(whole.quarterTurns, turns);
      expect(whole.rect.longestSide, closeTo(180, 8));
      expect(whole.rect.shortestSide, inInclusiveRange(8, 30));
      // İlk yarı: satırın BAŞINDAN (dönük satırda da) ortasına kadar.
      final half = markupLinesForDrag(chars, at(61), at(149)).single;
      expect(half.rect.longestSide, closeTo(90, 12));
      expect((half.rect.center - at(105)).distance, lessThan(12));
    });
  }

  test('dikey Japonca / Çince sütun (Identity-V) tek satırdır', () async {
    final path = '${dir.path}/dikey_yazim.pdf';
    await File(path).writeAsBytes(
      _identityPdf((await rootBundle.load(kTextBoxFontAsset)).buffer.asUint8List(), encoding: 'Identity-V'),
    );
    final chars = await openChars(path);
    final glyphs = [for (final c in chars) if (c.rect.width > 0.01 && c.rect.height > 0.01) c];
    expect(glyphs, hasLength(9));
    final lines = markupLinesForDrag(chars, glyphs.first.rect.center, glyphs.last.rect.center);
    expect([for (final l in lines) l.quarterTurns], [1, 1, 1], reason: '$lines'); // tek harflik sütun da
    // PDFium sütunları soldan sağa sıralar: tek harflik, sonra dörder harflik iki sütun.
    expect([for (final l in lines) l.rect.height > 50], [false, true, true], reason: '$lines');

    final flat = '${dir.path}/yatay_yazim.pdf';
    await File(flat).writeAsBytes(
      _identityPdf((await rootBundle.load(kTextBoxFontAsset)).buffer.asUint8List(), encoding: 'Identity-H'),
    );
    expect({for (final c in await openChars(flat)) c.quarterTurns}, {0});
  });

  /// [text] içerikli, 16 puntoluk Japonca (ya da [firstChar]'lı) sayfanın satırları.
  Future<List<MarkupLine>> linesOf(String name, String text, {int firstChar = 0x3042, String encoding = 'Identity-H'}) async {
    final font = (await rootBundle.load(kTextBoxFontAsset)).buffer.asUint8List();
    final path = '${dir.path}/$name.pdf';
    await File(path).writeAsBytes(_identityPdf(font, encoding: encoding, firstChar: firstChar, text: text));
    final chars = await openChars(path);
    final glyphs = [for (final c in chars) if (c.rect.width > 0.01 && c.rect.height > 0.01) c];
    return markupLinesForDrag(chars, glyphs.first.rect.center, glyphs.last.rect.center);
  }

  test('harfleri ayrı ayrı yazılmış dikey Japonca sütun (Chrome) tek satırdır', () async {
    const column = '1 0 0 1 200 260 Tm <0024> Tj 0 -15.7 Td <0025> Tj 0 -15.7 Td <0026> Tj 0 -15.7 Td <0027> Tj';
    for (final encoding in ['Identity-H', 'Identity-V']) {
      final lines = await linesOf('chrome_$encoding', column, encoding: encoding);
      expect([for (final l in lines) l.quarterTurns], [1], reason: '$encoding: $lines');
    }
    // Rakam ya da Latin harf sütunu dikey yazı değildir.
    expect({for (final l in await linesOf('latin_sutun', column, firstChar: 0x41)) l.quarterTurns}, {0});
  });

  test('yatay Japonca yatay kalır: tek harflik satırın altındaki satır da bölünmez', () async {
    final lines = await linesOf(
      'yatay_japonca',
      // Tek harflik satır; altında (1,1 harf boyu) her harfi ayrı nesne olan dört harflik satır.
      '1 0 0 1 100 200 Tm <0024> Tj 0 -17.6 Td <0025> Tj 9.6 0 Td <0026> Tj 9.6 0 Td <0027> Tj 9.6 0 Td <0028> Tj',
    );
    expect([for (final l in lines) l.quarterTurns], [0, 0], reason: '$lines');
  });

  for (final (name, flip) in [('sayfa aynalı', true), ('metin aynalı', false)]) {
    test('eksi puntoyla yazılmış düz metin baş aşağı sayılmaz ($name)', () async {
      // Bazı .NET rapor programlarının yazdığı biçim: aynalı eksen, eksi punto, eksi yatay ölçek.
      final upright = flip
          ? 'ET q 1 0 0 -1 0 300 cm BT -100 Tz /F1 -16 Tf 1 0 0 1 60 100 Tm <0024002500260027> Tj ET Q BT'
          : '-100 Tz /F1 -16 Tf 1 0 0 -1 60 200 Tm <0024002500260027> Tj';
      final lines = await linesOf('eksi_$flip', upright, firstChar: 0x41);
      expect([for (final l in lines) l.quarterTurns], [0], reason: '$lines');
      expect(lines.single.rect.left, closeTo(60, 3));
      expect(lines.single.rect.width, greaterThan(25));
    });
  }

  test('yönler açık belgeden okunur: dosya bu arada silinse de kaybolmaz', () async {
    final file = File('${dir.path}/silinen.pdf');
    final source = pdf.PdfDocument();
    final page = pdf.PdfPage(source, pageFormat: const pdf.PdfPageFormat(300, 300));
    page.getGraphics()
      ..setTransform(Matrix4.identity()..translateByDouble(150, 100, 0, 1)..rotateZ(math.pi / 2))
      ..drawString(pdf.PdfFont.helvetica(source), 12, 'Sutun', 0, 0);
    await file.writeAsBytes(await source.save());
    var removed = false;
    final chars = await openChars(
      file.path,
      beforeRead: () async {
        try {
          await file.delete();
          removed = true;
        } on FileSystemException {
          // Windows açık dosyayı sildirmez; diğer sistemlerde sınanır.
        }
      },
    );
    expect({for (final c in chars) c.quarterTurns}, {3}, reason: 'silindi: $removed');
  });
}

/// [p]'yi [center] çevresinde saat yönünde [turns] çeyrek döndürür (y aşağı).
Offset _turnAround(Offset p, Offset center, int turns) {
  var d = p - center;
  for (var i = 0; i < turns; i++) {
    d = Offset(-d.dy, d.dx);
  }
  return center + d;
}

/// CID fontlu küçük PDF. Varsayılan içerik: dört, dört ve bir harflik üç metin nesnesi.
/// 0x24–0x30 glifleri [firstChar]'dan başlayan karakterlere karşılık gelir.
List<int> _identityPdf(
  List<int> font, {
  required String encoding,
  int firstChar = 0x41,
  String text =
      '1 0 0 1 220 260 Tm <0024002500260027> Tj 1 0 0 1 160 260 Tm <00280029002A002B> Tj '
      '1 0 0 1 100 260 Tm <002C> Tj',
}) {
  final bytes = <int>[...latin1.encode('%PDF-1.7\n')];
  final offsets = <int>[];
  void object(String head, [List<int>? stream]) {
    offsets.add(bytes.length);
    bytes.addAll(latin1.encode('${offsets.length} 0 obj\n$head\n'));
    if (stream != null) {
      bytes
        ..addAll(latin1.encode('stream\n'))
        ..addAll(stream)
        ..addAll(latin1.encode('\nendstream\n'));
    }
    bytes.addAll(latin1.encode('endobj\n'));
  }

  final content = latin1.encode('BT /F1 16 Tf $text ET');
  final toUnicode = latin1.encode(
    '/CIDInit /ProcSet findresource begin 12 dict begin begincmap /CMapName /T def /CMapType 2 def '
    '1 begincodespacerange <0000> <FFFF> endcodespacerange 1 beginbfrange <0024> <0030> <${firstChar.toRadixString(16).padLeft(4, '0')}> endbfrange '
    'endcmap end end',
  );
  object('<< /Type /Catalog /Pages 2 0 R >>');
  object('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  object(
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 300] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
  );
  object('<< /Length ${content.length} >>', content);
  object('<< /Type /Font /Subtype /Type0 /BaseFont /T /Encoding /$encoding /DescendantFonts [6 0 R] /ToUnicode 9 0 R >>');
  object(
    '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /T /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) '
    '/Supplement 0 >> /FontDescriptor 7 0 R /DW 600 /CIDToGIDMap /Identity >>',
  );
  object(
    '<< /Type /FontDescriptor /FontName /T /Flags 4 /FontBBox [0 -300 1000 1000] /ItalicAngle 0 /Ascent 1000 '
    '/Descent -300 /CapHeight 700 /StemV 80 /FontFile2 8 0 R >>',
  );
  object('<< /Length ${font.length} /Length1 ${font.length} >>', font);
  object('<< /Length ${toUnicode.length} >>', toUnicode);
  final xref = bytes.length;
  bytes.addAll(
    latin1.encode(
      'xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n'
      '${[for (final o in offsets) '${'$o'.padLeft(10, '0')} 00000 n \n'].join()}'
      'trailer << /Size ${offsets.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF',
    ),
  );
  return bytes;
}
