import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfree/core/files/safe_file_writer.dart';
import 'package:pdfree/core/pdf/export/export_plan.dart';
import 'package:pdfree/core/pdf/models/form_field.dart';
import 'package:pdfree/core/pdf/pdf_engine.dart';
import 'package:pdfree/core/pdf/pdf_password.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfrx/pdfrx.dart';

import 'postprocess/raw_pdf_builder.dart';

/// Form okuma / doldurma ve kataloğu koruyan dışa aktarmanın GERÇEK PDFium testi.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late PdfrxPdfEngine engine;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('pdfree_form_');
    Pdfrx.cacheDirectoryPath = dir.path;
    await pdfrxFlutterInitialize();
  });
  tearDownAll(() => dir.deleteSync(recursive: true));
  setUp(() => engine = PdfrxPdfEngine());
  tearDown(() => engine.closeAll());

  Future<String?> noPassword(PasswordRequest _) async => null;

  /// Her sayfada yer imi, metin alanı ve onay kutusu olan form.
  Future<String> writeForm(String name, {int pages = 3}) async {
    final doc = pw.Document();
    for (var i = 1; i <= pages; i++) {
      doc.addPage(
        pw.Page(
          build: (context) => pw.Column(
            children: [
              pw.Outline(name: 'b$i', title: 'Bölüm $i', child: pw.Text('Page $i')),
              pw.SizedBox(height: 20),
              pw.TextField(name: 'ad$i', width: 200, height: 24, value: 'eski$i'),
              pw.SizedBox(height: 20),
              pw.Checkbox(name: 'onay$i', value: false),
            ],
          ),
        ),
      );
    }
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(await doc.save());
    return file.path;
  }

  Future<String> export(ExportPlan plan, String name) async {
    final out = '${dir.path}/$name';
    await SafeFileWriter.commit(await engine.exportToTemp(plan, nearPath: out), out);
    return out;
  }

  test('form alanları okunur: ad, tür, değer, konum', () async {
    final src = await engine.open(await writeForm('okuma.pdf'), promptPassword: noPassword);
    final info = await engine.readForm(src.id);

    final text = info.byName('ad2').single;
    expect(text.kind, FormFieldKind.text);
    expect(text.value, 'eski2');
    expect(text.pageIndex, 1);
    expect(text.isFillable, isTrue);
    // Sayfa uzayı: sol-üst orijinli, sayfanın içinde
    expect(text.rect.width, closeTo(200, 1));
    expect(text.rect.top, greaterThan(0));
    expect(text.rect.bottom, lessThan(842));

    final box = info.byName('onay1').single;
    expect(box.kind, FormFieldKind.checkbox);
    expect(box.checked, isFalse);
    expect(box.exportValue, isNotEmpty);
    expect(info.originalValue('onay1'), kFormOff);
  });

  test('formu olmayan belge boş form bilgisi döndürür', () async {
    final doc = pw.Document()..addPage(pw.Page(build: (_) => pw.Text('x')));
    final path = '${dir.path}/formsuz.pdf';
    await File(path).writeAsBytes(await doc.save());
    final src = await engine.open(path, promptPassword: noPassword);
    expect((await engine.readForm(src.id)).widgets, isEmpty);
  });

  test('form değerleri kaydedilir, yer imleri korunur, sayfalar yeniden düzenlenir', () async {
    final src = await engine.open(await writeForm('doldur.pdf'), promptPassword: noPassword);
    final info = await engine.readForm(src.id);
    final checkValue = info.byName('onay3').single.exportValue;

    final edits = formEditsFor(info, {
      'ad1': 'Yeni değer ğüşİı',
      'ad3': 'Üçüncü',
      'onay3': checkValue,
      'ad2': 'eski2', // değişmedi → düzenleme üretilmez
    });
    expect(edits, hasLength(3));

    // Sayfa 2 silinir, 3 başa alınıp döndürülür.
    final out = await export(
      ExportPlan(
        baseSourceId: src.id,
        formEdits: edits,
        pages: [
          ExportPage(sourceId: src.id, sourceIndex: 2, quarterTurns: 1),
          ExportPage(sourceId: src.id, sourceIndex: 0),
        ],
      ),
      'doldurulmus.pdf',
    );

    final result = await engine.open(out, promptPassword: noPassword);
    expect(result.pageCount, 2);
    final saved = await engine.readForm(result.id);
    expect(saved.byName('ad1').single.value, 'Yeni değer ğüşİı');
    expect(saved.byName('ad3').single.value, 'Üçüncü');
    expect(saved.byName('onay3').single.checked, isTrue);
    expect(saved.byName('onay1').single.checked, isFalse);
    // Alanlar yeni sayfa sırasında: sayfa 3'ün alanları artık ilk sayfada.
    expect(saved.byName('ad3').single.pageIndex, 0);
    expect(saved.byName('ad1').single.pageIndex, 1);

    final doc = engine.documentOf(result.id)!;
    await doc.loadPagesProgressively();
    expect(doc.pages[0].rotation, PdfPageRotation.clockwise90);
    expect((await doc.pages[0].loadStructuredText(ensureLoaded: true)).fullText, contains('3'));
    // Katalog korundu: yer imleri hâlâ var.
    final outline = await doc.loadOutline();
    expect(outline, isNotEmpty);
  });

  test('aynı adlı alan birden çok sayfadaysa her sayfadaki görünüm yeni değerle yazılır', () async {
    final doc = pw.Document(compress: false);
    for (var i = 1; i <= 2; i++) {
      doc.addPage(pw.Page(build: (_) => pw.TextField(name: 'adsoyad', width: 200, height: 24, value: 'ESKIAD')));
    }
    final path = '${dir.path}/tekrar.pdf';
    await File(path).writeAsBytes(await doc.save());
    final src = await engine.open(path, promptPassword: noPassword);
    final info = await engine.readForm(src.id);
    expect(info.byName('adsoyad'), hasLength(2));
    // 1. sayfa silinir, değer değiştirilir: kalan (2.) sayfadaki görünüm de yeni olmalı.
    final out = await export(
      ExportPlan(
        baseSourceId: src.id,
        pages: [ExportPage(sourceId: src.id, sourceIndex: 1)],
        formEdits: formEditsFor(info, {'adsoyad': 'YENIAD'}),
      ),
      'tekrar_dolu.pdf',
    );
    final text = _allStreamsText(File(out).readAsBytesSync());
    expect(text, contains('YENIAD'));
    expect(text, isNot(contains('ESKIAD')), reason: 'eski görünüm (ve değer) kalmamalı');
  });

  test('başka dosyadan sayfa eklenir, boş sayfa oluşturulur', () async {
    final a = await engine.open(await writeForm('a.pdf', pages: 2), promptPassword: noPassword);
    final b = await engine.open(await writeForm('b.pdf', pages: 2), promptPassword: noPassword);
    final out = await export(
      ExportPlan(
        baseSourceId: a.id,
        pages: [
          ExportPage(sourceId: b.id, sourceIndex: 1),
          const ExportPage.blank(Size(300, 400)),
          ExportPage(sourceId: a.id, sourceIndex: 0),
        ],
      ),
      'karisik.pdf',
    );
    final result = await engine.open(out, promptPassword: noPassword);
    expect(result.pageCount, 3);
    final doc = engine.documentOf(result.id)!;
    await doc.loadPagesProgressively();
    expect(doc.pages[1].width, closeTo(300, 0.5));
    expect(doc.pages[1].height, closeTo(400, 0.5));
    expect((await doc.pages[0].loadStructuredText(ensureLoaded: true)).fullText, contains('2'));
    expect((await doc.pages[2].loadStructuredText(ensureLoaded: true)).fullText, contains('1'));
  });

  test('kaynak dosya açıkken yerinde değiştirildiyse bozuk dosya yazılmaz (SourceChangedException)', () async {
    final path = await writeForm('degisen.pdf', pages: 2);
    final src = await engine.open(path, promptPassword: noPassword);
    final other = pw.Document()..addPage(pw.Page(build: (_) => pw.Text('baska')));
    // Windows'ta açık dosyanın üzerine yazılamayabilir; o durumda senaryo oluşmaz.
    try {
      await File(path).writeAsBytes(await other.save());
    } on FileSystemException {
      return;
    }
    await expectLater(
      engine.exportToTemp(
        ExportPlan(baseSourceId: src.id, pages: [ExportPage(sourceId: src.id, sourceIndex: 1)]),
        nearPath: '${dir.path}/bellekten.pdf',
      ),
      throwsA(isA<SourceChangedException>()),
    );
  });

  test('birleştirilen dosyadan bazı sayfalar alınınca ortak kaynaktaki atılan sayfanın resmi kalmaz', () async {
    String stream(String c, {String extra = ''}) => '<< /Length ${c.length} $extra >>\nstream\n$c\nendstream';
    String image(String marker) => '<< /Type /XObject /Subtype /Image /Width 2 /Height 2 /BitsPerComponent 8 '
        '/ColorSpace /DeviceGray /Length 4 /Name /$marker >>\nstream\n${String.fromCharCodes([0, 255, 255, 0])}\nendstream';
    // B: iki sayfa, tek ortak /Resources (FPDF/TCPDF tarzı).
    final b = File('${dir.path}/ortak.pdf')
      ..writeAsBytesSync(
        buildRawPdf({
          1: '<< /Type /Catalog /Pages 2 0 R >>',
          2: '<< /Type /Pages /Kids [3 0 R 5 0 R] /Count 2 >>',
          3: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 400] /Contents 4 0 R /Resources 10 0 R >>',
          4: stream('q 100 0 0 100 0 0 cm /ImA Do Q'),
          5: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 400] /Contents 6 0 R /Resources 10 0 R >>',
          6: stream('q 100 0 0 100 0 0 cm /ImB Do Q'),
          10: '<< /XObject << /ImA 11 0 R /ImB 12 0 R >> >>',
          11: image('ACIKRESIM'),
          12: image('GIZLIRESIM'),
        }),
      );
    final a = await engine.open(await writeForm('ana.pdf', pages: 1), promptPassword: noPassword);
    final merged = await engine.open(b.path, promptPassword: noPassword);
    final out = await export(
      ExportPlan(
        baseSourceId: a.id,
        pages: [ExportPage(sourceId: a.id, sourceIndex: 0), ExportPage(sourceId: merged.id, sourceIndex: 0)],
      ),
      'birlesik.pdf',
    );
    final text = _allStreamsText(File(out).readAsBytesSync());
    expect(text, contains('ACIKRESIM'));
    expect(text, isNot(contains('GIZLIRESIM')));
  });

  test('karma AcroForm + XFA formun alanları okunur (doldurulabilir)', () async {
    final path = '${dir.path}/karma.pdf';
    File(path).writeAsBytesSync(
      buildRawPdf({
        1: '<< /Type /Catalog /Pages 2 0 R /AcroForm << /Fields [5 0 R] /XFA [(datasets) 6 0 R] >> >>',
        2: '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        3: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 400] /Annots [5 0 R] >>',
        5: '<< /Type /Annot /Subtype /Widget /FT /Tx /T (ad) /V (eski) /Rect [50 50 250 80] /P 3 0 R /F 4 >>',
        6: '<< /Length 11 >>\nstream\n<xfa></xfa>\nendstream',
      }),
    );
    final src = await engine.open(path, promptPassword: noPassword);
    final info = await engine.readForm(src.id);
    expect(info.byName('ad'), hasLength(1));
    expect(info.byName('ad').single.value, 'eski');
  });

  test('şifre istenip son işlem şifreleyemezse şifresiz dosya üretilmez', () async {
    // Şifreleyemeyen (yalnızca kopyalayan) son işlemle çalışan motor.
    final failing = PdfrxPdfEngine(postProcessor: copyPostProcessor);
    addTearDown(failing.closeAll);
    final src = await failing.open(await writeForm('sifre.pdf', pages: 1), promptPassword: noPassword);
    await expectLater(
      failing.exportToTemp(
        ExportPlan(baseSourceId: src.id, pages: [ExportPage(sourceId: src.id, sourceIndex: 0)], password: 'gizli123'),
        nearPath: '${dir.path}/sifreli.pdf',
      ),
      throwsA(anything),
    );
    final leftovers = dir.listSync().where((e) => e.path.endsWith('.tmp'));
    expect(leftovers, isEmpty, reason: 'yarım kalan geçici dosya silinmeli');
  });

  test('AES-256: şifreyle kaydedilir; şifresiz açılmaz, doğru şifreyle form ve yer imleri sağlam', () async {
    final src = await engine.open(await writeForm('koru.pdf', pages: 2), promptPassword: noPassword);
    final out = await export(
      ExportPlan(
        baseSourceId: src.id,
        pages: [ExportPage(sourceId: src.id, sourceIndex: 0), ExportPage(sourceId: src.id, sourceIndex: 1)],
        password: 'Gizli şifre 42',
      ),
      'korunan.pdf',
    );
    await expectLater(PdfDocument.openFile(out), throwsA(isA<PdfPasswordException>()));
    final asked = <int>[];
    final result = await engine.open(
      out,
      promptPassword: (r) async {
        asked.add(r.attempt);
        return r.attempt == 1 ? 'yanlış' : 'Gizli şifre 42';
      },
    );
    expect(asked, [1, 2], reason: 'yanlış şifreden sonra yeniden sorulur');
    expect(result.isEncrypted, isTrue);
    expect(result.pageCount, 2);
    final info = await engine.readForm(result.id);
    expect(info.byName('ad2').single.value, 'eski2', reason: 'form alanları şifreli dosyada da okunur');
    expect(await engine.documentOf(result.id)!.loadOutline(), isNotEmpty);
  });

  test('127 bayttan uzun şifre: kayıt takılmaz, normalize edilmiş şifreyle açılır', () async {
    final src = await engine.open(await writeForm('uzun.pdf', pages: 1), promptPassword: noPassword);
    final long = 'ş' * 80; // 160 bayt (ör. başka bir uygulamada konmuş şifre)
    final out = await export(
      ExportPlan(
        baseSourceId: src.id,
        pages: [ExportPage(sourceId: src.id, sourceIndex: 0)],
        password: normalizePdfPassword(long),
      ),
      'uzun_sifreli.pdf',
    );
    final reopened = await engine.open(out, promptPassword: (r) async => r.attempt == 1 ? normalizePdfPassword(long) : null);
    expect(reopened.isEncrypted, isTrue);
  });

  test('gizlilik: silinen sayfanın metni ve eski form değeri kaydedilen dosyada hiç kalmaz', () async {
    // Sıkıştırmasız fixture: işaretler ham baytlarda aranabilir.
    final doc = pw.Document(compress: false);
    for (final marker in ['KALANSAYFA', 'GIZLISAYFA']) {
      doc.addPage(
        pw.Page(
          build: (_) => pw.Column(
            children: [
              pw.Text(marker),
              pw.TextField(name: 'f$marker', width: 200, height: 24, value: 'ESKI$marker'),
            ],
          ),
        ),
      );
    }
    final path = '${dir.path}/gizli.pdf';
    await File(path).writeAsBytes(await doc.save());
    expect(String.fromCharCodes(File(path).readAsBytesSync()), contains('GIZLISAYFA'));

    final src = await engine.open(path, promptPassword: noPassword);
    final info = await engine.readForm(src.id);
    final out = await export(
      ExportPlan(
        baseSourceId: src.id,
        pages: [ExportPage(sourceId: src.id, sourceIndex: 0)],
        formEdits: formEditsFor(info, {'fKALANSAYFA': 'YENIDEGER'}),
      ),
      'temiz.pdf',
    );
    // Tüm akışlar açılarak aranır (Flate ile sıkıştırılmış olabilirler).
    final text = _allStreamsText(File(out).readAsBytesSync());
    expect(text, contains('YENIDEGER'));
    expect(text, isNot(contains('GIZLISAYFA')), reason: 'silinen sayfanın içeriği');
    expect(text, isNot(contains('ESKIGIZLISAYFA')), reason: 'silinen sayfanın form değeri');
    expect(text, isNot(contains('ESKIKALANSAYFA')), reason: 'değiştirilen alanın eski görünümü');
    final result = await engine.open(out, promptPassword: noPassword);
    expect(result.pageCount, 1);
  });
}

/// Dosyanın ham baytları + açılabilen tüm Flate akışlarının içeriği (Latin-1 metin olarak).
String _allStreamsText(List<int> bytes) {
  final raw = String.fromCharCodes(bytes);
  final buffer = StringBuffer(raw);
  final start = RegExp(r'stream\r?\n');
  for (final match in start.allMatches(raw)) {
    final end = raw.indexOf('endstream', match.end);
    if (end < 0) continue;
    try {
      buffer.write(String.fromCharCodes(zlib.decode(bytes.sublist(match.end, end).toList())));
    } catch (_) {
      // Flate değil ya da sonda satır sonu var: kırpıp bir kez daha dene.
      try {
        buffer.write(String.fromCharCodes(zlib.decode(bytes.sublist(match.end, end - 2).toList())));
      } catch (_) {}
    }
  }
  return buffer.toString();
}
