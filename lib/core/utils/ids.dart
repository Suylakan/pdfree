import 'dart:math';

final _random = Random();
int _counter = 0;

/// Oturum içinde benzersiz kısa kimlik üretir (sayfa, işaretleme vb. için).
String newId([String prefix = 'id']) {
  _counter = (_counter + 1) & 0xFFFFFF;
  final time = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final rnd = _random.nextInt(0x7FFFFFFF).toRadixString(36);
  return '$prefix-$time-$rnd-$_counter';
}
