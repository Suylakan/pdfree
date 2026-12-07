import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/errors/app_failure.dart';
import 'package:pdfree/core/files/pdf_file_validator.dart';

import '../../helpers/pdf_fixtures.dart';

void main() {
  late Directory dir;
  const validator = PdfFileValidator();

  setUp(() => dir = Directory.systemTemp.createTempSync('pdfree_validator_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('geçerli PDF kabul edilir', () async {
    final path = await writeTestPdf(dir);
    await expectLater(validator.ensureReadablePdf(path), completes);
  });

  test('olmayan dosya → FileNotFoundFailure', () {
    expect(validator.ensureReadablePdf('${dir.path}/yok.pdf'), throwsA(isA<FileNotFoundFailure>()));
  });

  test('.pdf uzantılı ama PDF olmayan dosya → NotAPdfFailure', () async {
    final file = File('${dir.path}/sahte.pdf')..writeAsStringSync('Bu bir metin dosyasıdır');
    expect(validator.ensureReadablePdf(file.path), throwsA(isA<NotAPdfFailure>()));
  });

  test('boş dosya → NotAPdfFailure', () async {
    final file = File('${dir.path}/bos.pdf')..writeAsBytesSync(const []);
    expect(validator.ensureReadablePdf(file.path), throwsA(isA<NotAPdfFailure>()));
  });

  test('imza ilk 1024 bayt içinde (önünde çöp veri) olsa da kabul edilir', () {
    final bytes = [...List.filled(500, 0x20), ...ascii.encode('%PDF-1.7')];
    expect(PdfFileValidator.containsPdfSignature(bytes), isTrue);
    expect(PdfFileValidator.containsPdfSignature(ascii.encode('%PD')), isFalse);
  });

  test('uzantı kontrolü büyük/küçük harf duyarsız', () {
    expect(PdfFileValidator.hasPdfExtension('Rapor.PDF'), isTrue);
    expect(PdfFileValidator.hasPdfExtension('rapor.pdf.txt'), isFalse);
  });
}
