import 'package:intl/intl.dart';

/// Dosya boyutunu okunur biçimde verir: 532 KB, 1,4 MB …
String formatBytes(int bytes, {String locale = 'tr'}) {
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = unit == 0 || value >= 100 ? 0 : 1;
  final number = NumberFormat.decimalPatternDigits(locale: locale, decimalDigits: digits).format(value);
  return '$number ${units[unit]}';
}
