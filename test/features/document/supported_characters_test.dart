import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/features/document/presentation/widgets/supported_characters.dart';

void main() {
  String? rejected;
  TextEditingValue format(String text, {bool multiline = false, int? cursor}) {
    rejected = null;
    return SupportedCharacters((r) => r < 0x2000, (c) => rejected = c, multiline: multiline).formatEditUpdate(
      TextEditingValue.empty,
      TextEditingValue(text: text, selection: TextSelection.collapsed(offset: cursor ?? text.length)),
    );
  }

  test('desteklenen metin aynen geçer', () {
    expect(format('Şğı 12').text, 'Şğı 12');
    expect(rejected, isNull);
  });

  test('desteklenmeyen karakter atılır ve bildirilir; imleç yerinde kalır', () {
    final value = format('a👍b👍c', cursor: 4);
    expect(value.text, 'abc');
    expect(value.selection.extentOffset, 2);
    expect(rejected, '👍');
  });

  test('yapıştırılan satır sonu tek satırda boşluk olur, çok satırlıda kalır', () {
    expect(format('a\nb\tc').text, 'a b c');
    expect(rejected, isNull);
    expect(format('a\nb\tc', multiline: true).text, 'a\nb c');
  });
}
