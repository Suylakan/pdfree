import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/files/safe_file_writer.dart';
import 'package:pdfree/core/pdf/export/export_plan.dart';
import 'package:pdfree/core/pdf/font_rename.dart';
import 'package:pdfree/core/pdf/pdf_engine.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_objects.dart';
import 'package:pdfree/core/pdf/text_lines.dart';
import 'package:pdfree/features/document/application/export_plan_builder.dart';
import 'package:pdfrx/pdfrx.dart';

import 'postprocess/raw_pdf_builder.dart';

/// Metin düzenleme sayfanın GERİ KALANINI bozmamalı: içerik akışı yerinde yamalanır.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late Uint8List noto;
  var counter = 0;
  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('pdfree_text_patch_');
    Pdfrx.cacheDirectoryPath = dir.path;
    await pdfrxFlutterInitialize();
    noto = (await rootBundle.load(kTextBoxFontAsset)).buffer.asUint8List();
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  /// [content] içerikli tek sayfalık belge; [resources] ek kaynaklar (Font hariç).
  Future<String> write(
    String content, {
    String resources = '',
    String fonts = '',
    Map<int, String> extra = const {},
    String? contents,
  }) async {
    final objects = simpleDocument(content: content)
      ..[3] = '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents ${contents ?? '4 0 R'} '
          '/Resources << /Font << /F1 5 0 R /F2 6 0 R $fonts >> $resources >> >>'
      ..[6] = '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>'
      ..addAll(extra);
    final path = '${dir.path}/in${counter++}.pdf';
    await File(path).writeAsBytes(buildRawPdf(objects));
    return path;
  }

  Future<List<PdfTextLine>> linesOf(String path) async {
    final engine = PdfrxPdfEngine();
    final source = await engine.open(path, promptPassword: (_) async => null);
    final lines = groupTextLines(await engine.readTextObjects(source.id, 0));
    await engine.closeAll();
    return lines;
  }

  Future<String> edit(String path, Map<String, String> edits, {int turns = 0}) async {
    final engine = PdfrxPdfEngine();
    addTearDown(engine.closeAll);
    final source = await engine.open(path, promptPassword: (_) async => null);
    final lines = groupTextLines(await engine.readTextObjects(source.id, 0));
    final plan = ExportPlan(
      baseSourceId: source.id,
      fontBytes: noto,
      pages: [
        ExportPage(
          sourceId: source.id,
          sourceIndex: 0,
          quarterTurns: turns,
          ops: [
            for (final MapEntry(key: old, value: text) in edits.entries)
              ReplaceTextOp(
                lines: [
                  ReplaceLineOp(
                    objects: lines.firstWhere((l) => l.text == old, orElse: () => fail('"$old" yok: ${lines.map((l) => l.text)}')).objects,
                    originalText: old,
                    newText: text,
                  ),
                ],
              ),
          ],
        ),
      ],
    );
    final out = '${dir.path}/out${counter++}.pdf';
    await SafeFileWriter.commit(await engine.exportToTemp(plan, nearPath: out), out);
    return out;
  }

  Future<(String, Uint8List)> inspect(String path) async {
    final doc = await PdfDocument.openFile(path);
    final page = doc.pages.first;
    final text = (await page.loadStructuredText(ensureLoaded: true)).fullText;
    final image = (await page.render(width: 612, height: 792, fullWidth: 612, fullHeight: 792, backgroundColor: 0xFFFFFFFF))!;
    final pixels = Uint8List.fromList(image.pixels);
    image.dispose();
    await doc.dispose();
    return (text, pixels);
  }

  /// [from, to) satırları (üstten, piksel) dışında iki görüntü aynı mı?
  int differences(Uint8List a, Uint8List b, {required int from, required int to}) {
    var count = 0;
    for (var y = 0; y < 792; y++) {
      if (y >= from && y < to) continue;
      for (var i = y * 612 * 4; i < (y + 1) * 612 * 4; i++) {
        if (a[i] != b[i]) count++;
      }
    }
    return count;
  }

  String contentOf(String path) {
    final pdf = ParsedPdf.file(path);
    final page = pdf.numbers.map((n) => pdf[n]).whereType<PdfDict>().firstWhere((d) => d.nameOf('Type') == 'Page');
    final stream = pdf.doc.resolve(page['Contents'])! as PdfStream;
    final text = String.fromCharCodes(pdf.streamData(stream));
    pdf.doc.close();
    return text;
  }

  String allTextOf(String path) {
    final pdf = ParsedPdf.file(path);
    final text = pdf.allText();
    pdf.doc.close();
    return text;
  }

  test('CMYK renk, degrade, satır içi resim, desen ve diğer satırlar aynen kalır', () async {
    const content = 'q 0 0.9 0.9 0 k 72 600 200 40 re f Q\n'
        'q 300 600 200 40 re W n /Sh1 sh Q\n'
        'q 60 0 0 60 72 500 cm BI /W 2 /H 2 /CS /RGB /BPC 8 /F /AHx ID FF000000FF000000FFFFFF00> EI Q\n'
        '/Pattern cs /P1 scn 300 500 200 60 re f\n'
        'BT /F1 20 Tf 72 700 Td (Edit me 2025) Tj ET\n'
        'BT 0.8 0 0.9 0.1 k /F2 18 Tf 1.5 Tc 72 440 Td (Kept CMYK line) Tj ET';
    final path = await write(
      content,
      resources: '/Shading << /Sh1 7 0 R >> /Pattern << /P1 8 0 R >>',
      extra: {
        7: '<< /ShadingType 2 /ColorSpace /DeviceRGB /Coords [300 0 500 0] '
            '/Function << /FunctionType 2 /Domain [0 1] /C0 [1 0 0] /C1 [0 0 1] /N 1 >> >>',
        8: '<< /Type /Pattern /PatternType 1 /PaintType 1 /TilingType 1 /BBox [0 0 10 10] /XStep 10 /YStep 10 '
            '/Resources << >> /Length 27 >>\nstream\n0 0.6 0 rg 0 0 5 5 re f    \nendstream',
      },
    );
    final (_, before) = await inspect(path);
    final out = await edit(path, {'Edit me 2025': 'Edited 2026'});
    final (text, after) = await inspect(out);
    expect(text, contains('Edited 2026'));
    expect(text, contains('Kept CMYK line'));
    expect(text, isNot(contains('2025')));
    // Düzenlenen satır üstten 72–100 bandında; dışındaki her piksel aynı.
    expect(differences(before, after, from: 70, to: 102), 0);
    final written = contentOf(out);
    expect(written, contains('0.8 0 0.9 0.1 k /F2 18 Tf 1.5 Tc 72 440 Td (Kept CMYK line) Tj'));
    expect(written, contains('/Sh1 sh'));
    expect(written, isNot(contains('PDFreeEdit')), reason: 'geçici nesneler akışta kalmaz');
    expect(allTextOf(out), isNot(contains('Edit me 2025')), reason: 'eski metin dosyada kalmaz');
  });

  test('durumu akışlar arasında bölünmüş /Contents: sonraki akıştaki metin kaybolmaz', () async {
    const first = 'q BT /F1 20 Tf 50 700 Td (Edit me) Tj ET 1 0 0 rg';
    const second = 'BT 50 650 Td (Second) Tj 0 -30 Td (Third) Tj ET Q';
    final path = await write(
      first,
      contents: '[4 0 R 7 0 R]',
      extra: {7: '<< /Length ${second.length} >>\nstream\n$second\nendstream'},
    );
    final (_, before) = await inspect(path);
    final out = await edit(path, {'Edit me': 'Edited text'});
    final (text, after) = await inspect(out);
    expect(text, allOf(contains('Edited text'), contains('Second'), contains('Third')));
    expect(differences(before, after, from: 70, to: 100), 0);
  });

  test('aynı adlı iki font: dokunulmayan satır aynı fontla kalır', () async {
    const content = 'BT /F1 20 Tf 72 700 Td (Tarih 2025) Tj ET BT /F3 20 Tf 72 650 Td (\\200eker a\\201a k\\202z) Tj ET';
    final path = await write(
      content,
      fonts: '/F3 7 0 R',
      extra: {
        7: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding << /Type /Encoding '
            '/BaseEncoding /WinAnsiEncoding /Differences [128 /scedilla /gbreve /dotlessi] >> >>',
      },
    );
    final (original, before) = await inspect(path);
    final kept = original.split('\n').firstWhere((l) => l.contains('eker')).trim();
    final out = await edit(path, {'Tarih 2025': 'Tarih 2026'});
    final (text, after) = await inspect(out);
    expect(text, contains(kept));
    expect(differences(before, after, from: 70, to: 100), 0);
  });

  test('birbirinin ardından devam eden metinler: yalnızca satırın kalanı kayar', () async {
    // Tj'ler konum vermeden ardışık; sonraki satır Td ile (satır başına göre) gelir.
    const content = 'BT /F1 14 Tf 72 700 Td (Toplam ) Tj /F2 14 Tf (1500) Tj /F1 14 Tf ( TL ) Tj [(ve) -300 (KDV)] TJ '
        '0 -24 Td (Alt satir) Tj T* ET';
    final path = await write(content);
    final before = await linesOf(path);
    expect(before.map((l) => l.text), ['Toplam 1500 TL ve KDV', 'Alt satir']);
    final out = await edit(path, {'Toplam 1500 TL ve KDV': 'Toplam 1500000 TL ve KDV'});
    final after = await linesOf(out);
    expect(after.map((l) => l.text), ['Toplam 1500000 TL ve KDV', 'Alt satir']);
    // Kalın rakamların her biri 0.556 em.
    const shift = 3 * 0.556 * 14;
    expect(after[0].objects[2].origin.dx - before[0].objects[2].origin.dx, closeTo(shift, 0.05));
    expect(after[0].objects[3].origin.dx - before[0].objects[3].origin.dx, closeTo(shift, 0.05));
    expect(after[0].objects[1].fontName, 'Helvetica-Bold');
    expect(after[1].first.origin, offsetMoreOrLessEquals(before[1].first.origin, epsilon: 0.01));
    // İlk parça silinince ardındakiler onun yerine gelir.
    final shorter = await linesOf(await edit(path, {'Toplam 1500 TL ve KDV': '1500 TL ve KDV'}));
    expect(shorter[0].text, '1500 TL ve KDV');
    expect(shorter[0].first.origin.dx, closeTo(72, 0.05));
    expect(shorter[1].first.origin, offsetMoreOrLessEquals(before[1].first.origin, epsilon: 0.01));
  });

  test("' ve \" operatörleri: yan etkileri korunur", () async {
    const content = 'BT /F1 12 Tf 14 TL 72 700 Td (Bir) Tj (Iki) \' 2 1 (Uc dort) " (Bes) \' ET';
    final path = await write(content);
    final before = await linesOf(path);
    expect(before.map((l) => l.text), ['Bir', 'Iki', 'Uc dort', 'Bes']);
    final out = await edit(path, {'Iki': 'Ikinci', 'Uc dort': 'Uc'});
    final after = await linesOf(out);
    expect(after.map((l) => l.text), ['Bir', 'Ikinci', 'Uc', 'Bes']);
    for (var i = 0; i < 4; i++) {
      expect(after[i].first.origin, offsetMoreOrLessEquals(before[i].first.origin, epsilon: 0.01));
    }
    expect(after[3].bounds.right, closeTo(before[3].bounds.right, 0.05), reason: '" ile kurulan harf aralığı sürer');
  });

  test('iki kez basılmış (sahte kalın) metin: ikinci kopya da kalkar', () async {
    const content = 'BT /F1 16 Tf 72 700 Td (Total 2025) Tj ET BT /F1 16 Tf 72.4 700 Td (Total 2025) Tj ET';
    final out = await edit(await write(content), {'Total 2025': 'Total 2099'});
    final (text, _) = await inspect(out);
    expect(text.trim(), 'Total 2099');
    expect(contentOf(out), isNot(contains('Total 2025')));
  });

  test('/ActualText eski metni taşımaz, etiket kalır', () async {
    const content = 'BT /F1 16 Tf 72 700 Td /Span <</ActualText (OLD-1234) /MCID 3>> BDC (OLD-1234) Tj EMC ( tail) Tj ET';
    final out = await edit(await write(content), {'OLD-1234 tail': 'NEW-9999 tail'});
    final (text, _) = await inspect(out);
    expect(text.trim(), 'NEW-9999 tail');
    expect(contentOf(out), contains('/MCID 3'));
    expect(allTextOf(out), isNot(contains('OLD-1234')));
  });

  test('üst simge satırla birlikte kayar, üzerine binilmez', () async {
    const content = 'BT /F1 16 Tf 72 700 Td (100 m) Tj 6 Ts /F1 9 Tf (2) Tj 0 Ts /F1 16 Tf ( alan) Tj ET';
    final path = await write(content);
    final objects = (await linesOf(path)).expand((l) => l.objects).toList();
    double x(List<PdfTextObject> list, String text) => list.firstWhere((o) => o.text.trim() == text).origin.dx;
    final out = await edit(path, {'100 m alan': '1000 m alan'});
    final after = (await linesOf(out)).expand((l) => l.objects).toList();
    const shift = 0.556 * 16;
    expect(x(after, '2') - x(objects, '2'), closeTo(shift, 0.05));
    expect(x(after, 'alan') - x(objects, 'alan'), closeTo(shift, 0.05));
  });

  test('tablo sütunu: yer varsa sonraki hücreler yerinde kalır', () async {
    const content = 'BT /F1 12 Tf 50 700 Td (5 adet) Tj ET BT /F1 12 Tf 97 700 Td (1500 TL) Tj ET '
        'BT /F1 12 Tf 154 700 Td (KDV) Tj ET';
    final path = await write(content);
    expect((await linesOf(path)).single.text, '5 adet 1500 TL KDV');
    final same = (await linesOf(await edit(path, {'5 adet 1500 TL KDV': '6 adet 1500 TL KDV'}))).single;
    expect(same.objects.map((o) => o.origin.dx.round()), [50, 97, 154]);
    // Sığmayan metin ise kalanı iter.
    final pushed = (await linesOf(await edit(path, {'5 adet 1500 TL KDV': '5555 adet 1500 TL KDV'}))).single;
    expect(pushed.objects[1].origin.dx, closeTo(97 + 3 * 0.556 * 12, 0.1));
  });

  test('biçim sınırındaki boşluk gerçek genişliği kadar kaydırır', () async {
    const content = 'BT /F2 20 Tf 72 700 Td (Toplam:) Tj /F1 20 Tf (1500 TL) Tj ET';
    final path = await write(content);
    final before = (await linesOf(path)).single;
    final after = (await linesOf(await edit(path, {'Toplam:1500 TL': 'Toplam: 1500 TL'}))).single;
    expect(after.text, 'Toplam: 1500 TL');
    expect(after.objects.last.origin.dx - before.objects.last.origin.dx, closeTo(0.278 * 20, 0.05));
    expect(after.objects.last.fontName, 'Helvetica');
  });

  test('sayfa 180° döndürülmüşken de kaydedilir', () async {
    const content = 'BT /F1 20 Tf 72 700 Td (Merhaba) Tj ET BT /F1 20 Tf 160 700 Td (dunya) Tj ET';
    final path = await write(content);
    final out = await edit(path, {'Merhaba dunya': 'Merhaba evren'}, turns: 2);
    final (text, _) = await inspect(out);
    expect(text, contains('evren'));
    expect(text, isNot(contains('dunya')));
  });

  test('yedek font: kalın / italik yapay verilir, sonraki metnin biçimi bozulmaz', () async {
    const content = 'BT 0.2 0.8 0 0 k 1 0 0 RG /F3 18 Tf 72 700 Td (Tutar) Tj ( sonu) Tj 0 -30 Td (Alt satir) Tj ET '
        '72 600 m 300 600 l S';
    final path = await write(
      content,
      fonts: '/F3 7 0 R',
      extra: {7: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-BoldOblique >>'},
    );
    final before = await linesOf(path);
    final (_, pixels) = await inspect(path);
    final out = await edit(path, {'Tutar sonu': 'Tutarı ₺ sonu'});
    final after = await linesOf(out);
    expect(after.map((l) => l.text), ['Tutarı ₺ sonu', 'Alt satir']);
    expect(after[0].first.fontName, kEmbeddedFontName);
    expect(after[0].objects.last.fontName, 'Helvetica-BoldOblique');
    expect(after[1].first.origin, offsetMoreOrLessEquals(before[1].first.origin, epsilon: 0.01));
    final (_, edited) = await inspect(out);
    expect(differences(pixels, edited, from: 68, to: 102), 0, reason: 'alt satır ve çizgi (renk, kalınlık) aynı');
    expect(contentOf(out), contains('0.2 0.8 0 0 K'), reason: 'yapay kalının konturu dolgu rengiyle (CMYK)');
  });

  test('yedek fontta da olmayan karakter kaydedilmez, açık hata verir', () async {
    final path = await write('BT /F1 20 Tf 72 700 Td (Durum) Tj ET');
    await expectLater(edit(path, {'Durum': 'Durum 日本'}), throwsA(isA<TextEditGlyphException>()));
  });

  test('ASCII85 ile kodlanmış içerik (ReportLab)', () async {
    // "BT /F1 20 Tf 72 700 Td (Hello) Tj ET"
    const plain = 'BT /F1 20 Tf 72 700 Td (Hello) Tj ET';
    final encoded = '${_ascii85(plain.codeUnits)}~>';
    final path = await write(
      '',
      contents: '7 0 R',
      extra: {7: '<< /Filter /ASCII85Decode /Length ${encoded.length} >>\nstream\n$encoded\nendstream'},
    );
    final after = await linesOf(await edit(path, {'Hello': 'Hallo'}));
    expect(after.single.text, 'Hallo');
  });

  test('ortak içerik akışı: yalnızca düzenlenen sayfa değişir', () async {
    final objects = simpleDocument(content: 'BT /F1 20 Tf 72 700 Td (Ortak metin) Tj ET')
      ..[2] = '<< /Type /Pages /Kids [3 0 R 7 0 R] /Count 2 >>'
      ..[7] = '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>';
    final path = '${dir.path}/shared.pdf';
    await File(path).writeAsBytes(buildRawPdf(objects));
    final engine = PdfrxPdfEngine();
    addTearDown(engine.closeAll);
    final source = await engine.open(path, promptPassword: (_) async => null);
    final line = groupTextLines(await engine.readTextObjects(source.id, 1)).single;
    final out = '${dir.path}/shared_out.pdf';
    await SafeFileWriter.commit(
      await engine.exportToTemp(
        ExportPlan(
          baseSourceId: source.id,
          fontBytes: noto,
          pages: [
            ExportPage(sourceId: source.id, sourceIndex: 0, ops: const []),
            ExportPage(
              sourceId: source.id,
              sourceIndex: 1,
              ops: [
                ReplaceTextOp(lines: [ReplaceLineOp(objects: line.objects, originalText: line.text, newText: 'Yeni metin')]),
              ],
            ),
          ],
        ),
        nearPath: out,
      ),
      out,
    );
    final doc = await PdfDocument.openFile(out);
    final texts = [for (final page in doc.pages) (await page.loadStructuredText(ensureLoaded: true)).fullText.trim()];
    await doc.dispose();
    expect(texts, ['Ortak metin', 'Yeni metin']);
  });
}

String _ascii85(List<int> data) {
  final out = StringBuffer();
  for (var i = 0; i < data.length; i += 4) {
    final n = data.length - i < 4 ? data.length - i : 4;
    var v = 0;
    for (var k = 0; k < 4; k++) {
      v = v << 8 | (k < n ? data[i + k] : 0);
    }
    final chars = List.filled(5, 0);
    for (var k = 4; k >= 0; k--) {
      chars[k] = v % 85 + 0x21;
      v ~/= 85;
    }
    out.write(String.fromCharCodes(chars.take(n + 1)));
  }
  return '$out';
}
