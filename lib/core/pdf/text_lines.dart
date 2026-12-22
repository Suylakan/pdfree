import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// Sayfadaki bir metin nesnesinin (PDF'teki tek bir Tj / TJ gösterimi) özeti.
///
/// KOORDİNATLAR: döndürülmemiş sayfa uzayı, sol-üst orijin, punto (işaretleme katmanıyla aynı).
/// Saf veridir; PDFium isolate'inden gönderilebilir.
@immutable
class PdfTextObject {
  const PdfTextObject({
    required this.index,
    required this.text,
    required this.bounds,
    required this.origin,
    required this.direction,
    required this.fontSize,
    required this.fontKey,
    required this.fontName,
    required this.color,
    required this.renderMode,
    this.bold = false,
    this.italic = false,
  });

  /// Sayfa nesneleri arasındaki sırası (FPDFPage_GetObject dizini).
  final int index;
  final String text;
  final Rect bounds;

  /// İlk karakterin taban çizgisi başlangıcı.
  final Offset origin;

  /// Taban çizgisi yönü (birim vektör; soldan sağa yatay metinde (1, 0)).
  final Offset direction;

  /// Etkin yazı boyutu (punto; dönüşüm ölçeği dahil).
  final double fontSize;

  /// Aynı font = aynı anahtar.
  final int fontKey;
  final String fontName;

  /// ARGB dolgu rengi.
  final int color;

  /// PDF metin çizim modu (0 dolgu, 1 kontur, 2 ikisi, 3 görünmez, 4-7 kırpma).
  final int renderMode;
  final bool bold;
  final bool italic;

  /// Taban çizgisine dik "yukarı" yön (sayfa uzayında y aşağı doğru arttığı için).
  Offset get up => Offset(direction.dy, -direction.dx);

  /// Ekranda görünen, düzenlenebilir metin mi? (Görünmez OCR katmanı ve kırpma metni değil.)
  bool get isVisible => renderMode <= 2 || (renderMode >= 4 && renderMode <= 6);

  /// Aynı biçimde mi (font, boyut, renk, çizim modu)?
  bool sameStyle(PdfTextObject other) =>
      fontKey == other.fontKey &&
      (fontSize - other.fontSize).abs() < 0.05 * math.max(fontSize, other.fontSize) &&
      color == other.color &&
      renderMode == other.renderMode;
}

/// Bir metin satırındaki aynı biçimli ardışık nesneler.
@immutable
class TextRun {
  const TextRun(this.first, this.last, this.start, this.end);

  /// Satırdaki nesne dizinleri [first, last] (kapalı aralık).
  final int first;
  final int last;

  /// Satır metnindeki karakter aralığı [start, end).
  final int start;
  final int end;
}

/// Görsel bir metin satırı: aynı taban çizgisinde, birbirine yakın metin nesneleri.
@immutable
class PdfTextLine {
  const PdfTextLine({required this.objects, required this.text, required this.ranges, required this.runs});

  /// Okuma sırasıyla (taban çizgisi boyunca) nesneler.
  final List<PdfTextObject> objects;

  /// Satırın metni: nesnelerin metinleri; aralarında boşluk varsa bir boşluk eklenir.
  final String text;

  /// Her nesnenin [text] içindeki aralığı [start, end).
  final List<(int, int)> ranges;
  final List<TextRun> runs;

  PdfTextObject get first => objects.first;

  Rect get bounds => objects.skip(1).fold(objects.first.bounds, (r, o) => r.expandToInclude(o.bounds));

  /// En çok karakteri taşıyan biçim (önizleme ve düzenleyici için).
  PdfTextObject get dominant {
    var best = objects.first;
    var bestLength = -1;
    for (final run in runs) {
      final length = run.end - run.start;
      if (length > bestLength) {
        bestLength = length;
        best = objects[run.first];
      }
    }
    return best;
  }

  /// Satırın taban çizgisi boyunca kapladığı aralık (ilk nesnenin başlangıcına göre).
  double alongOf(Offset p) => (p - first.origin).dx * first.direction.dx + (p - first.origin).dy * first.direction.dy;
}

/// Bir satırdaki düzenlemenin PDF'e uygulanacak en küçük hâli: [first]..[last] nesneleri
/// kaldırılıp yerine [replacement] yazılır; sonraki nesneler genişlik farkı kadar kayar.
@immutable
class TextLineEdit {
  const TextLineEdit(this.first, this.last, this.replacement, {this.closesGap = false});

  /// Satırdaki nesne dizinleri (kapalı aralık).
  final int first;
  final int last;
  final String replacement;

  /// Değişiklik [last]'tan sonraki boşluğu da kapsıyor: sonraki nesne yeni metnin hemen
  /// ardına gelir (boşluk korunmaz).
  final bool closesGap;

  @override
  bool operator ==(Object other) =>
      other is TextLineEdit &&
      other.first == first &&
      other.last == last &&
      other.replacement == replacement &&
      other.closesGap == closesGap;

  @override
  int get hashCode => Object.hash(first, last, replacement, closesGap);

  @override
  String toString() => 'TextLineEdit($first..$last, "$replacement"${closesGap ? ', closesGap' : ''})';
}

/// Metin nesnelerini satırlara ayırır (okuma sırasıyla: yukarıdan aşağı, soldan sağa).
///
/// Aynı satır: yönleri aynı, taban çizgileri arasındaki dik uzaklık < boyutun %20'si ve
/// aradaki boşluk < 1,2 em (daha büyük boşluk tablo sütunu sayılır, ayrı satır olur).
List<PdfTextLine> groupTextLines(List<PdfTextObject> objects) {
  final candidates = objects.where((o) => o.isVisible && o.text.trim().isNotEmpty && o.fontSize > 0).toList();
  // Aynı yöndekiler, taban çizgisinin dik konumuna ve sonra satır boyunca konuma göre sıralanır.
  double across(PdfTextObject o) => o.origin.dx * o.up.dx + o.origin.dy * o.up.dy;
  double along(PdfTextObject o, Offset p) => p.dx * o.direction.dx + p.dy * o.direction.dy;
  final groups = <List<PdfTextObject>>[];
  for (final o in candidates) {
    final group = groups.where((g) {
      final f = g.first;
      final dot = f.direction.dx * o.direction.dx + f.direction.dy * o.direction.dy;
      final size = math.min(f.fontSize, o.fontSize);
      return dot > 0.999 && (across(f) - across(o)).abs() < 0.2 * size;
    }).firstOrNull;
    if (group == null) {
      groups.add([o]);
    } else {
      group.add(o);
    }
  }
  final lines = <PdfTextLine>[];
  for (final group in groups) {
    final f = group.first;
    // Nesnenin satır boyunca başlangıç / bitişi (sınır kutusunun köşelerinin izdüşümü).
    (double, double) extent(PdfTextObject o) {
      final b = o.bounds;
      final values = [for (final c in [b.topLeft, b.topRight, b.bottomLeft, b.bottomRight]) along(f, c)];
      final start = math.min(along(f, o.origin), values.reduce(math.min));
      return (start, values.reduce(math.max));
    }

    group.sort((a, b) => along(f, a.origin).compareTo(along(f, b.origin)));
    var current = <PdfTextObject>[group.first];
    var currentEnd = extent(group.first).$2;
    for (final o in group.skip(1)) {
      final (start, end) = extent(o);
      final em = math.max(o.fontSize, current.last.fontSize);
      if (start - currentEnd > 1.2 * em) {
        lines.add(buildTextLine(current));
        current = [o];
        currentEnd = end;
      } else {
        current.add(o);
        currentEnd = math.max(currentEnd, end);
      }
    }
    lines.add(buildTextLine(current));
  }
  // Okuma sırası: yukarıdan aşağı (satır yüksekliğinin yarısı tolerans), sonra soldan sağa.
  lines.sort((a, b) {
    final ay = a.bounds.center.dy;
    final by = b.bounds.center.dy;
    final tolerance = 0.5 * math.min(a.first.fontSize, b.first.fontSize);
    if ((ay - by).abs() > tolerance) return ay.compareTo(by);
    return a.bounds.left.compareTo(b.bounds.left);
  });
  return lines;
}

/// Satır boyunca sıralı [objects] nesnelerinden satırı kurar (metin, aralıklar, gruplar).
/// Kaydederken aynı fonksiyonla yeniden kurulur: ekrandaki satır metniyle birebir aynı olmalı.
PdfTextLine buildTextLine(List<PdfTextObject> objects) {
  final f = objects.first;
  double along(Offset p) => (p - f.origin).dx * f.direction.dx + (p - f.origin).dy * f.direction.dy;
  double endOf(PdfTextObject o) {
    final b = o.bounds;
    return [for (final c in [b.topLeft, b.topRight, b.bottomLeft, b.bottomRight]) along(c)].reduce(math.max);
  }

  final buffer = StringBuffer();
  final ranges = <(int, int)>[];
  for (var i = 0; i < objects.length; i++) {
    final o = objects[i];
    if (i > 0) {
      final previous = objects[i - 1];
      final gap = along(o.origin) - endOf(previous);
      final text = buffer.toString();
      final needsSpace = gap > 0.2 * math.max(o.fontSize, previous.fontSize) &&
          !text.endsWith(' ') &&
          !o.text.startsWith(' ');
      if (needsSpace) buffer.write(' ');
    }
    final start = buffer.length;
    buffer.write(o.text);
    ranges.add((start, buffer.length));
  }
  final runs = <TextRun>[];
  var first = 0;
  for (var i = 1; i <= objects.length; i++) {
    if (i == objects.length || !objects[i].sameStyle(objects[first])) {
      runs.add(TextRun(first, i - 1, ranges[first].$1, ranges[i - 1].$2));
      first = i;
    }
  }
  return PdfTextLine(objects: objects, text: buffer.toString(), ranges: ranges, runs: runs);
}

/// [line] metninin [newText] olması için en az nesneyi yeniden yazan düzenlemeyi bulur.
/// Değişiklik yoksa `null`.
///
/// Ortak baş ve son ekler korunur; yalnızca değişen bölgeye dokunan nesneler yeniden
/// yazılır (dokunulmayan kelimeler kendi yerinde / aralığında kalır). İki nesne arasındaki
/// boşluk değiştiyse soldaki nesne büyür.
TextLineEdit? planLineEdit(PdfTextLine line, String newText) {
  final old = line.text;
  if (old == newText) return null;
  var prefix = 0;
  final maxPrefix = math.min(old.length, newText.length);
  while (prefix < maxPrefix && old.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
    prefix++;
  }
  var suffix = 0;
  final maxSuffix = math.min(old.length, newText.length) - prefix;
  while (suffix < maxSuffix &&
      old.codeUnitAt(old.length - 1 - suffix) == newText.codeUnitAt(newText.length - 1 - suffix)) {
    suffix++;
  }
  // Vekil çiftin (emoji vb.) ortasından bölme.
  if (prefix > 0 && prefix < old.length && _isLowSurrogate(old.codeUnitAt(prefix))) prefix--;
  if (suffix > 0 && old.length - suffix > 0 && _isLowSurrogate(old.codeUnitAt(old.length - suffix))) suffix--;
  final start = prefix;
  final end = old.length - suffix; // [start, end) eski metinde değişen bölge
  final ranges = line.ranges;

  int first;
  int last;
  if (start == end) {
    // Saf ekleme: noktayı içeren (ya da onunla biten) ilk nesne büyür.
    first = ranges.indexWhere((r) => r.$1 <= start && start <= r.$2);
    if (first < 0) first = start <= ranges.first.$1 ? 0 : ranges.length - 1;
    last = first;
  } else {
    first = ranges.indexWhere((r) => r.$2 > start);
    if (first < 0) first = ranges.length - 1;
    last = ranges.lastIndexWhere((r) => r.$1 < end);
    if (last < 0) last = 0;
    // Değişen bölge soldaki boşlukta başlıyorsa soldaki nesne de katılır.
    if (first > 0 && start < ranges[first].$1) first--;
    if (last < first) last = first;
  }
  final closesGap = start != end && last + 1 < ranges.length && end > ranges[last].$2;
  final from = ranges[first].$1;
  final to = closesGap ? ranges[last + 1].$1 : ranges[last].$2;
  final replacement = newText.substring(from, newText.length - (old.length - to));
  // Soldaki nesne yalnızca boşluk için katıldıysa ve metni değişmediyse yeniden yazılmaz.
  if (!closesGap && last > first && replacement == old.substring(from, ranges[first].$2)) {
    return TextLineEdit(first + 1, last, '');
  }
  return TextLineEdit(first, last, replacement, closesGap: closesGap);
}

bool _isLowSurrogate(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;
