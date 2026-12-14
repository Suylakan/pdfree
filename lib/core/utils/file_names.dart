import 'dart:convert';

import 'package:path/path.dart' as p;

/// Üretilen dosya adlarının ön adı için bayt sınırı: üstüne eklenen son ekler
/// (" (sıkıştırılmış).pdf", "-001.png", geçici dosya adı) ile 255 baytı aşmasın.
const kMaxBaseNameBytes = 150;

/// Belge dosya adından, üretilecek dosyaların ön adı: `Rapor.pdf` → `Rapor`
/// (ör. `Rapor-001.png`, `Rapor (sıkıştırılmış).pdf`).
///
/// Baştaki noktalar atılır (Linux/macOS'ta gizli dosya olmasın); ad boş kalırsa [fallback].
String exportBaseName(String documentFileName, {String fallback = 'belge'}) {
  var name = p.basename(documentFileName);
  name = name.toLowerCase().endsWith('.pdf') ? name.substring(0, name.length - 4) : p.withoutExtension(name);
  name = name.replaceFirst(RegExp(r'^\.+'), '').trim();
  if (name.isEmpty) return fallback;
  return truncateUtf8(name, kMaxBaseNameBytes).trim();
}

/// [text]'i karakter bölmeden en fazla [maxBytes] UTF-8 bayta kısaltır.
String truncateUtf8(String text, int maxBytes) {
  if (utf8.encode(text).length <= maxBytes) return text;
  final out = StringBuffer();
  var bytes = 0;
  for (final rune in text.runes) {
    final size = utf8.encode(String.fromCharCode(rune)).length;
    if (bytes + size > maxBytes) break;
    bytes += size;
    out.writeCharCode(rune);
  }
  return out.toString();
}
