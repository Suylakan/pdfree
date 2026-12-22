import 'package:flutter/services.dart';

/// Kaydedilemeyecek (gömülü fontta olmayan) karakterleri almaz ve [onRejected] ile bildirir.
class SupportedCharacters extends TextInputFormatter {
  SupportedCharacters(this.isSupported, this.onRejected, {this.multiline = false});

  final bool Function(int rune) isSupported;
  final ValueChanged<String> onRejected;

  /// Satır sonları korunsun mu? (Değilse boşluğa çevrilir.)
  final bool multiline;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    bool allowed(int rune) => rune >= 0x20 ? isSupported(rune) : multiline && rune == 0x0A;
    if (newValue.text.runes.every(allowed)) return newValue;
    // Yapıştırılan satır sonu / sekme boşluk olur, desteklenmeyenler atılır.
    String clean(String text) => String.fromCharCodes([
      for (final rune in text.runes)
        if (allowed(rune))
          rune
        else if (rune == 0x0A || rune == 0x09)
          0x20,
    ]);
    final rejected = {for (final rune in newValue.text.runes) if (rune >= 0x20 && !allowed(rune)) rune};
    if (rejected.isNotEmpty) onRejected(String.fromCharCodes(rejected));
    final end = newValue.selection.extentOffset.clamp(0, newValue.text.length);
    return TextEditingValue(
      text: clean(newValue.text),
      selection: TextSelection.collapsed(offset: clean(newValue.text.substring(0, end)).length),
    );
  }
}
