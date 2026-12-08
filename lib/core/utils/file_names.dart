import 'package:path/path.dart' as p;

/// Belge dosya adından, üretilecek dosyaların ön adı: `Rapor.pdf` → `Rapor`
/// (ör. `Rapor-001.png`, `Rapor (sıkıştırılmış).pdf`).
///
/// Baştaki noktalar atılır (Linux/macOS'ta gizli dosya olmasın); ad boş kalırsa [fallback].
String exportBaseName(String documentFileName, {String fallback = 'belge'}) {
  var name = p.basename(documentFileName);
  name = name.toLowerCase().endsWith('.pdf') ? name.substring(0, name.length - 4) : p.withoutExtension(name);
  name = name.replaceFirst(RegExp(r'^\.+'), '').trim();
  return name.isEmpty ? fallback : name;
}
