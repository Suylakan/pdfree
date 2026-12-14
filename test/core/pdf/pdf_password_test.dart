import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/pdf_password.dart';

void main() {
  test('ASCII olmayan boşluk normal boşluğa, görünmez karakterler silinir', () {
    expect(normalizePdfPassword('a b　c'), 'a b c');
    expect(normalizePdfPassword('gi­z​li'), 'giz li');
    expect(normalizePdfPassword('ş‍if﻿re'), 'şifre');
  });

  test('127 bayt sınırı karakter bölünmeden uygulanır', () {
    final long = 'ş' * 100; // 200 bayt
    final normalized = normalizePdfPassword(long);
    expect(utf8.encode(normalized).length, lessThanOrEqualTo(kMaxPdfPasswordBytes));
    expect(normalized, 'ş' * 63);
    expect(fitsPdfPasswordLimit('ş' * 63), isTrue);
    expect(fitsPdfPasswordLimit('ş' * 64), isFalse);
    expect(fitsPdfPasswordLimit('a' * 127), isTrue);
  });

  test('Türkçe şifre olduğu gibi kalır', () {
    expect(normalizePdfPassword('Gizli şifre 123 İıĞğ'), 'Gizli şifre 123 İıĞğ');
  });
}
