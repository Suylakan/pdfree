import 'dart:math' as math;
import 'dart:ui';

import 'package:pdfrx/pdfrx.dart';

import '../models/glyph_directions.dart';
import '../models/page_geometry.dart';

/// [text]'in karakter kutuları, döndürülmemiş sayfa uzayında (sol-üst orijin, punto).
///
/// [page], metnin alındığı AYNI sayfa olmalı: PDF koordinatı (sol-alt orijin) onun
/// döndürülmemiş yüksekliğiyle çevrilir.
List<Rect> charRectsInPageSpace(PdfPageText text, PdfPage page) {
  final h = PageGeometry.unrotate(Size(page.width, page.height), page.rotation.index).height;
  return [for (final r in text.charRects) Rect.fromLTRB(r.left, h - r.top, r.right, h - r.bottom)];
}

/// [charRectsInPageSpace] + her karakterin okuma yönü (çeyrek dönüş).
/// [directions]: `PdfEngine.readGlyphDirections` sonucu (AYNI sayfa).
List<({Rect rect, int quarterTurns})> directedCharsInPageSpace(
  PdfPageText text,
  PdfPage page,
  GlyphDirections directions,
) => directChars(text.fullText, charRectsInPageSpace(text, page), directions);

/// Yönleri ([directions], boşluklar hariç) sayfa metnindeki her karaktere dağıtır. Metin
/// yerleşimi boşlukları birleştirip satır sonlarını atabildiği için eşleme boşluk OLMAYAN
/// karakterlerin sırasıyla yapılır.
///
/// Yön karakter kutularından tahmin edilmez: kısa bir satırdan ("Ad") alttakine ("Soyad")
/// geçiş dikey yazıya, Arapça da baş aşağı yazıya benzer.
List<({Rect rect, int quarterTurns})> directChars(String text, List<Rect> charRects, GlyphDirections directions) {
  final rects = [...charRects];
  final length = math.min(text.length, rects.length);
  final space = RegExp(r'\s');
  final glyphs = [
    for (var i = 0; i < text.length; i++)
      if (!space.hasMatch(text[i])) i,
  ];
  final glyphTurns = directions.turns;
  final turns = List.filled(rects.length, glyphTurns.firstOrNull ?? 0);
  if (glyphs.length != glyphTurns.length) {
    // Beklenmez; yine de satırlar bölünmesin: sayfanın genel yönü kullanılır.
    final votes = List.filled(4, 0);
    for (final turns in glyphTurns) {
      votes[turns]++;
    }
    turns.fillRange(0, turns.length, votes.indexOf(votes.reduce(math.max)));
  } else {
    var next = 0;
    for (var i = 0; i < length; i++) {
      // Boşluk, önündeki karakterin yönündedir (satırı bölmesin).
      if (next < glyphs.length && glyphs[next] == i) {
        turns[i] = glyphTurns[next++];
      } else if (i > 0) {
        turns[i] = turns[i - 1];
      }
    }
    for (final run in directions.actualTextRuns) {
      if (run.end <= run.start || glyphs[run.end - 1] >= length) continue;
      _layOutActualText(rects, glyphs[run.start], glyphs[run.end - 1] + 1, turns[glyphs[run.start]]);
    }
  }
  return [for (final (i, rect) in rects.indexed) (rect: rect, quarterTurns: turns[i])];
}

/// PDFium, `/ActualText` karakterlerine nesnenin kutusunu soldan sağa dilimleyerek verir;
/// dönük metinde her dilim satır boyunca uzanır. Kutuyu okuma yönünde yeniden böler.
void _layOutActualText(List<Rect> rects, int start, int end, int turns) {
  if (turns == 0) return; // dilimler zaten doğru
  final first = rects[start], last = rects[end - 1];
  final sliced =
      (first.top - last.top).abs() < 0.1 && (first.bottom - last.bottom).abs() < 0.1 && first.left <= last.left;
  if (!sliced) return; // PDFium gerçek harf kutularını kullanmış
  final box = first.expandToInclude(last);
  final n = end - start;
  final w = box.width / n, h = box.height / n;
  for (var i = 0; i < n; i++) {
    rects[start + i] = switch (turns) {
      1 => Rect.fromLTWH(box.left, box.top + i * h, box.width, h),
      2 => Rect.fromLTWH(box.right - (i + 1) * w, box.top, w, box.height),
      _ => Rect.fromLTWH(box.left, box.bottom - (i + 1) * h, box.width, h),
    };
  }
}
