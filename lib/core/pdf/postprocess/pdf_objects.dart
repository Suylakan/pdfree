import 'dart:typed_data';

/// PDF nesne modeli (yeniden yazıcı için, saf Dart).
///
/// Değer türleri: [PdfNull], `bool`, `int`, `double`, [PdfName], [PdfString],
/// `List<Object>` (dizi), [PdfDict], [PdfRef] ve dolaylı nesne olarak [PdfStream].

/// Ayrıştırma / yazma sırasında oluşan iç hata. Dış API'de `PdfRewriteException` olur.
class PdfFormatException implements Exception {
  const PdfFormatException(this.message);

  final String message;

  @override
  String toString() => 'PdfFormatException: $message';
}

/// PDF `null` nesnesi.
final class PdfNull {
  const PdfNull._();

  static const PdfNull instance = PdfNull._();

  @override
  String toString() => 'null';
}

/// PDF adı (`/Ad`). [value], #xx kaçışları çözülmüş baytların latin1 karşılığıdır.
final class PdfName {
  const PdfName(this.value);

  final String value;

  @override
  bool operator ==(Object other) => other is PdfName && other.value == value;

  @override
  int get hashCode => value.hashCode ^ 0x5bd1e995;

  @override
  String toString() => '/$value';
}

/// PDF dizesi (bayt dizisi). [hex] yalnızca yazarken tercih bilgisidir.
final class PdfString {
  PdfString(this.bytes, {this.hex = false});

  /// Latin1 metinden dize (testler ve sabitler için).
  factory PdfString.latin1(String text, {bool hex = false}) =>
      PdfString(Uint8List.fromList(text.codeUnits.map((c) => c & 0xFF).toList()), hex: hex);

  final Uint8List bytes;
  final bool hex;

  /// Baytların latin1 karşılığı (ad ağacı anahtarı olarak kullanılır).
  String get latin1 => String.fromCharCodes(bytes);

  @override
  bool operator ==(Object other) {
    if (other is! PdfString || other.bytes.length != bytes.length) return false;
    for (var i = 0; i < bytes.length; i++) {
      if (other.bytes[i] != bytes[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(bytes);

  @override
  String toString() => '($latin1)';
}

/// Dolaylı nesne başvurusu (`N G R`).
final class PdfRef {
  const PdfRef(this.num, this.gen);

  final int num;
  final int gen;

  @override
  bool operator ==(Object other) => other is PdfRef && other.num == num && other.gen == gen;

  @override
  int get hashCode => num * 31 + gen;

  @override
  String toString() => '$num $gen R';
}

/// PDF sözlüğü. Anahtarlar #xx kaçışları çözülmüş ad metinleridir; sıra korunur.
final class PdfDict {
  PdfDict([Map<String, Object>? entries]) : entries = entries ?? <String, Object>{};

  final Map<String, Object> entries;

  Object? operator [](String key) => entries[key];

  void operator []=(String key, Object value) => entries[key] = value;

  Object? remove(String key) => entries.remove(key);

  bool containsKey(String key) => entries.containsKey(key);

  Iterable<String> get keys => entries.keys;

  int get length => entries.length;

  /// Değer doğrudan bir ad ise metni, değilse `null`.
  String? nameOf(String key) {
    final v = entries[key];
    return v is PdfName ? v.value : null;
  }

  @override
  String toString() => '<<${entries.entries.map((e) => '/${e.key} ${e.value}').join(' ')}>>';
}

/// Akış nesnesi: sözlük bellekte, veri ise girdi dosyasında ([offset], [length]).
///
/// [data] doluysa (yeniden sıkıştırılmış resim vb.) dosyadaki veri yerine o yazılır.
final class PdfStream {
  PdfStream(this.dict, {this.offset = -1, this.length = 0, this.data});

  final PdfDict dict;

  /// Ham (kodlanmış) verinin girdi dosyasındaki başlangıcı; bellek içi akışlarda -1.
  int offset;

  /// Ham verinin bayt uzunluğu.
  int length;

  /// Bellekteki (kodlanmış) veri; `null` ise dosyadan okunur.
  Uint8List? data;

  int get encodedLength => data?.length ?? length;

  @override
  String toString() => 'stream$dict[$encodedLength]';
}

/// Sözlükteki `/Filter` değerini ad listesine çevirir (yoksa boş).
List<String> filterNames(Object? filter) {
  if (filter is PdfName) return [filter.value];
  if (filter is List) {
    return [
      for (final f in filter)
        if (f is PdfName) f.value else '?',
    ];
  }
  return const [];
}
