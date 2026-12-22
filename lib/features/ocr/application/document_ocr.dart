import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/ocr/paddle_ocr_engine.dart';
import '../../../core/pdf/models/page_geometry.dart';
import '../../../core/pdf/models/page_overlay.dart';
import '../../../core/pdf/pdfrx/page_text_rects.dart';
import '../../document/domain/edit_session.dart';
import '../../document/domain/page_ref.dart';

/// Sayfada zaten (seçilebilir) metin varsa OCR gerekmez. Bundan az karakter = "metinsiz".
const kMinTextChars = 20;

/// Hangi sayfaların metni yok? (Taranmış / fotoğraf sayfaları.) Zaten OCR katmanı olanlar atlanır.
Future<List<String>> pagesWithoutText(
  PdfDocument viewDocument,
  EditSession session, {
  void Function(int done, int total)? onProgress,
  bool Function()? shouldStop,
}) async {
  final out = <String>[];
  for (var i = 0; i < session.pageCount && i < viewDocument.pages.length; i++) {
    if (shouldStop?.call() ?? false) throw const OcrCancelled();
    onProgress?.call(i, session.pageCount);
    final ref = session.pages[i];
    if (ref.overlays.any((o) => o is OcrTextOverlay)) continue;
    // Yalnızca metin gerekir: konumlar arayüz isolate'ine taşınmaz.
    final text = await viewDocument.pages[i].loadSearchText(ensureLoaded: true) ?? '';
    if (text.replaceAll(RegExp(r'\s+'), '').length < kMinTextChars) out.add(ref.id);
  }
  if (shouldStop?.call() ?? false) throw const OcrCancelled();
  return out;
}

/// [pageIds] sayfalarını ekrandaki hâlleriyle (döndürme dahil) çizer ve tanır. Sonuç:
/// sayfa kimliği → satırlar (döndürülmemiş sayfa uzayında, punto).
///
/// Çizim pdfrx'in arka plan işçisinde, tanıma ONNX Runtime'ın yerel iş parçacığında,
/// ön / son işlemler isolate'lerde yapılır: arayüz donmaz.
Future<Map<String, List<OcrTextLine>>> recognizePages({
  required PdfDocument viewDocument,
  required EditSession session,
  required List<String> pageIds,
  required OcrEngine engine,
  void Function(int done, int total)? onProgress,
  bool Function()? shouldStop,
  int longSidePixels = 2000,
}) async {
  final results = <String, List<OcrTextLine>>{};
  var done = 0;
  for (final id in pageIds) {
    if (shouldStop?.call() ?? false) throw const OcrCancelled();
    final index = session.indexOfPage(id);
    if (index < 0 || index >= viewDocument.pages.length) continue;
    final page = viewDocument.pages[index];
    // Belge sayfası için ~170 dpi: küçük yazılar da okunur, bellek sınırlı kalır.
    final scale = math.min(4.0, longSidePixels / math.max(page.width, page.height));
    final w = (page.width * scale).round();
    final h = (page.height * scale).round();
    final image = await page.render(
      width: w,
      height: h,
      fullWidth: w.toDouble(),
      fullHeight: h.toDouble(),
      backgroundColor: 0xFFFFFFFF,
    );
    if (image == null) continue;
    final Uint8List rgba;
    try {
      final bgra = image.pixels;
      rgba = await _bgraToRgbaInBackground(bgra);
    } finally {
      image.dispose();
    }
    if (shouldStop?.call() ?? false) throw const OcrCancelled();
    final lines = await engine.recognize(rgba, w, h, shouldStop: shouldStop);
    if (shouldStop?.call() ?? false) throw const OcrCancelled();
    final turns = page.rotation.index;
    final geometry = PageGeometry(
      unrotatedSize: PageGeometry.unrotate(Size(page.width, page.height), turns),
      quarterTurns: turns,
      viewRect: Offset.zero & Size(page.width, page.height),
    );
    results[id] = withoutExistingText([
      for (final line in lines)
        OcrTextLine(line.text, [for (final p in line.box) geometry.toPage(Offset(p.x / scale, p.y / scale))]),
    ], await _existingText(page));
    onProgress?.call(++done, pageIds.length);
  }
  return results;
}

/// Sayfada zaten seçilebilir olan karakterlerin kutuları (döndürülmemiş sayfa uzayı).
Future<List<Rect>> _existingText(PdfPage page) async {
  final text = await page.loadStructuredText(ensureLoaded: true);
  final rects = charRectsInPageSpace(text, page);
  return [
    for (var i = 0; i < rects.length && i < text.fullText.length; i++)
      if (text.fullText[i].trim().isNotEmpty && !rects[i].isEmpty) rects[i],
  ];
}

/// Sayfada zaten metin olan yerlerdeki OCR satırlarını atar: aynı yazı ikinci kez (görünmez)
/// eklenseydi arama ve kopyalamada iki kez çıkardı.
List<OcrTextLine> withoutExistingText(List<OcrTextLine> lines, List<Rect> existing) {
  if (existing.isEmpty) return lines;
  bool isCovered(OcrTextLine line) {
    if (line.quad.length != 4) return false;
    var inside = 0;
    final needed = math.max(1, (line.text.replaceAll(RegExp(r'\s+'), '').length * 0.3).ceil());
    for (final r in existing) {
      if (_insideQuad(line.quad, r.center) && ++inside >= needed) return true;
    }
    return false;
  }

  return [
    for (final line in lines)
      if (!isCovered(line)) line,
  ];
}

/// [p] dışbükey dörtgenin içinde mi? (Köşe sırasının yönü önemsiz.)
bool _insideQuad(List<Offset> quad, Offset p) {
  var positive = false;
  var negative = false;
  for (var i = 0; i < 4; i++) {
    final a = quad[i];
    final b = quad[(i + 1) % 4];
    final cross = (b.dx - a.dx) * (p.dy - a.dy) - (b.dy - a.dy) * (p.dx - a.dx);
    if (cross > 0) positive = true;
    if (cross < 0) negative = true;
  }
  return !(positive && negative);
}

// Kapanış üst düzey fonksiyonda oluşur: yalnızca piksel verisini yakalar.
Future<Uint8List> _bgraToRgbaInBackground(Uint8List bgra) => Isolate.run(() => bgraToRgba(bgra));

/// BGRA (PDFium) → RGBA (OCR ön işlemi).
Uint8List bgraToRgba(Uint8List bgra) {
  final out = Uint8List(bgra.length);
  for (var i = 0; i + 3 < bgra.length; i += 4) {
    out[i] = bgra[i + 2];
    out[i + 1] = bgra[i + 1];
    out[i + 2] = bgra[i];
    out[i + 3] = bgra[i + 3];
  }
  return out;
}

/// Sayfanın metni, kaydedilmemiş satır düzenlemeleri uygulanmış olarak.
Future<String> editedPageText(PdfPage page, PageRef ref) async {
  final edits = ref.overlays.whereType<TextEditOverlay>().toList();
  if (edits.isEmpty) return await page.loadSearchText(ensureLoaded: true) ?? '';
  final text = await page.loadStructuredText(ensureLoaded: true);
  return applyLineEdits(text.fullText, charRectsInPageSpace(text, page), edits);
}

/// [text] içinde, düzenlenen satırların karakterlerini (konumlarından bulunur: [rects])
/// yeni metinle değiştirir.
String applyLineEdits(String text, List<Rect> rects, List<TextEditOverlay> edits) {
  TextEditOverlay? editAt(int i) {
    if (i >= rects.length || text[i].trim().isEmpty) return null;
    return edits.where((e) => e.line.bounds.contains(rects[i].center)).firstOrNull;
  }

  final out = StringBuffer();
  final written = <TextEditOverlay>{};
  TextEditOverlay? previous;
  var spaces = ''; // karakterler arasındaki, henüz yazılmamış boşluk
  for (var i = 0; i < text.length; i++) {
    if (text[i].trim().isEmpty) {
      spaces += text[i];
      continue;
    }
    final edit = editAt(i);
    // Düzenlenen satırın kendi kelime araları eski metne aittir.
    if (edit == null || !identical(edit, previous)) out.write(spaces);
    spaces = '';
    if (edit == null) {
      out.write(text[i]);
    } else if (written.add(edit)) {
      out.write(edit.text);
    }
    previous = edit;
  }
  return '$out$spaces';
}

/// Belgenin metni (sayfa sırasıyla). Kaydedilmemiş OCR katmanı olan sayfada o katman,
/// diğerlerinde sayfanın kendi (seçilebilir) metni kullanılır; kaydedilmiş OCR sonucu
/// artık PDF'in içinde olduğundan ikinci yoldan gelir. [pageText] null ise yalnızca
/// OCR katmanları alınır.
Future<String> documentText(
  EditSession session, {
  Future<String> Function(int index)? pageText,
  String Function(int page)? pageHeader,
  bool Function()? shouldStop,
}) async {
  final buffer = StringBuffer();
  for (var i = 0; i < session.pageCount; i++) {
    if (shouldStop?.call() ?? false) break;
    final ocr = [
      for (final o in session.pages[i].overlays.whereType<OcrTextOverlay>())
        for (final line in o.lines) line.text,
    ];
    final text = ocr.isNotEmpty ? ocr.join('\n') : (await pageText?.call(i))?.trim() ?? '';
    if (text.isEmpty) continue;
    if (buffer.isNotEmpty) buffer.writeln();
    if (pageHeader != null) buffer.writeln(pageHeader(i + 1));
    buffer.writeln(text);
  }
  return buffer.toString().trimRight();
}

/// Resimlerden PDF oluşturulduktan sonra düzenleyici açılınca OCR çalışsın mı?
class OcrAfterOpenController extends Notifier<bool> {
  @override
  bool build() => false;

  void request() => state = true;

  /// İsteği alır ve sıfırlar (yalnızca bir kez çalışsın).
  bool take() {
    final pending = state;
    state = false;
    return pending;
  }
}

final ocrAfterOpenProvider = NotifierProvider<OcrAfterOpenController, bool>(OcrAfterOpenController.new);
