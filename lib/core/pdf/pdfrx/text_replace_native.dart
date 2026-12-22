import 'dart:ffi' as ffi;
import 'dart:math' as math;
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:pdfium_flutter/pdfium_flutter.dart';

import '../export/export_plan.dart';
import '../postprocess/pdf_text_patch.dart';
import '../text_lines.dart';
import 'native_util.dart';
import 'text_objects_native.dart';

/// Düzenlenen metin belgede bulunamadığında (dosya değişmiş) hata iletisinin öneki.
const kTextEditMismatch = 'TextEditMismatch';

/// Yeni metindeki bir karakter ne özgün fontta ne de yedek fontta varsa hata önekidir.
const kTextEditGlyphs = 'TextEditGlyphs';

/// Özgün metin satırı düzenlemelerini hazırlar ("gerçek satır düzenleme").
///
/// Sayfadaki özgün nesnelere DOKUNMAZ: PDFium var olan bir nesne değişince tüm içerik
/// akışını yeniden üretir ve renkleri, degradeleri, satır içi resimleri bozar. Burada
/// yalnızca yeni metin, işaretli nesneler olarak sayfanın sonuna eklenir ve özgün metin
/// operatörlerinin nasıl değişeceği [PageTextPatch] olarak döndürülür; asıl değişikliği
/// son işlemdeki `applyTextPatches` akışın içinde, yerinde yapar.
///
/// Font: yeni metnin tüm harfleri özgün (gömülü, çoğunlukla alt kümelenmiş) fontta bu
/// sayfada zaten kullanılmışsa ve geri okuma doğrulanırsa özgün font; değilse gömülü
/// Unicode font (Noto Sans). Paragraf yeniden akıtılmaz.
///
/// YALNIZCA PDFium worker isolate'inde.
class TextReplacer {
  TextReplacer(this._doc, this._fallbackFont);

  final FPDF_DOCUMENT _doc;
  final FPDF_FONT? Function() _fallbackFont;

  PDFium get _p => pdfium;

  /// Düzenlemeleri hazırlar; değişiklik yoksa `null`. Hedef nesneler bulunamazsa
  /// [kTextEditMismatch], karakter yazılamıyorsa [kTextEditGlyphs] önekli [StateError].
  PageTextPatch? prepare(
    FPDF_PAGE page,
    int pageIndex,
    List<ReplaceLineOp> edits, {
    required double left,
    required double top,
  }) {
    final objects = readPageTextObjects(page, left: left, top: top);
    final native = <int, _Native>{};
    final texts = <NativeTextRef>[];
    _readNative(page, native, texts);
    final usedChars = <int, Set<int>>{};
    for (final o in objects) {
      usedChars.putIfAbsent(o.fontKey, () => <int>{}).addAll(o.text.runes);
    }
    final textPage = _p.FPDFText_LoadPage(page);
    final chars = textPage == ffi.nullptr ? const <int, ObjectText>{} : readObjectTexts(textPage);
    if (textPage != ffi.nullptr) _p.FPDFText_ClosePage(textPage);

    final jobs = <(PdfTextLine, TextLineEdit)>[];
    final claimed = <int>{};
    for (final edit in edits) {
      final resolved = <PdfTextObject>[];
      for (final ref in edit.objects) {
        final found = _resolve(ref, objects);
        if (found == null || !claimed.add(found.index)) throw StateError('$kTextEditMismatch: "${ref.text}"');
        resolved.add(found);
      }
      final line = buildTextLine(resolved);
      if (line.text != edit.originalText) throw StateError('$kTextEditMismatch: "${edit.originalText}"');
      final plan = planLineEdit(line, edit.newText);
      if (plan != null) jobs.add((line, plan));
    }
    if (jobs.isEmpty) return null;
    final others = [
      for (final o in objects)
        if (!claimed.contains(o.index)) o,
    ];
    return PageTextPatch(
      pageIndex: pageIndex,
      texts: texts,
      edits: [for (final (line, plan) in jobs) _prepareLine(page, line, plan, others, native, usedChars, chars)],
    );
  }

  int _nextId = 0;

  /// Sayfadaki TÜM üst düzey metin nesneleri (okunabilir metni olmayanlar dahil).
  void _readNative(FPDF_PAGE page, Map<int, _Native> native, List<NativeTextRef> texts) {
    final matrix = calloc<FS_MATRIX>();
    final size = calloc<ffi.Float>();
    try {
      final count = _p.FPDFPage_CountObjects(page);
      for (var i = 0; i < count; i++) {
        final obj = _p.FPDFPage_GetObject(page, i);
        if (obj == ffi.nullptr || _p.FPDFPageObj_GetType(obj) != FPDF_PAGEOBJ_TEXT) continue;
        if (_p.FPDFPageObj_GetMatrix(obj, matrix) == 0 || _p.FPDFTextObj_GetFontSize(obj, size) == 0) {
          throw StateError('$kTextEditMismatch: metin nesnesi okunamadı');
        }
        final m = matrix.ref;
        final ref = NativeTextRef(m.a, m.b, m.c, m.d, m.e, m.f, size.value);
        native[i] = _Native(obj, texts.length, ref);
        texts.add(ref);
      }
    } finally {
      calloc.free(matrix);
      calloc.free(size);
    }
  }

  /// Kayıttaki nesneyi sayfada bulur: önce aynı dizinde, olmazsa aynı metin ve konumda.
  static PdfTextObject? _resolve(PdfTextObject ref, List<PdfTextObject> objects) {
    bool same(PdfTextObject o) =>
        o.text == ref.text &&
        (o.bounds.left - ref.bounds.left).abs() < 0.5 &&
        (o.bounds.top - ref.bounds.top).abs() < 0.5 &&
        (o.bounds.right - ref.bounds.right).abs() < 0.5 &&
        (o.bounds.bottom - ref.bounds.bottom).abs() < 0.5;
    for (final o in objects) {
      if (o.index == ref.index && same(o)) return o;
    }
    for (final o in objects) {
      if (same(o)) return o;
    }
    return null;
  }

  /// Düzenlemenin uygulanabilecek hâlleri, tercih sırasıyla: önce nesnenin yalnızca değişen
  /// kısmını yazan (kodları karakterlerle birebir eşleşiyorsa geçerli), sonra tümünü yazan.
  List<TextLinePatch> _prepareLine(
    FPDF_PAGE page,
    PdfTextLine line,
    TextLineEdit plan,
    List<PdfTextObject> others,
    Map<int, _Native> native,
    Map<int, Set<int>> usedChars,
    Map<int, ObjectText> chars,
  ) {
    final style = line.objects[plan.first];
    final em = style.fontSize;
    final dir = style.direction;
    double along(Offset p) => (p - style.origin).dx * dir.dx + (p - style.origin).dy * dir.dy;
    double across(Offset p) => (p - style.origin).dx * style.up.dx + (p - style.origin).dy * style.up.dy;
    double endOf(PdfTextObject o) {
      final b = o.bounds;
      return [for (final c in [b.topLeft, b.topRight, b.bottomLeft, b.bottomRight]) along(c)].reduce(math.max);
    }

    final removed = line.objects.sublist(plan.first, plan.last + 1);
    final after = line.objects.sublist(plan.last + 1);
    final removedEnd = removed.map(endOf).reduce(math.max);
    final lineEnd = line.objects.map(endOf).reduce(math.max);

    // Satıra ait olmayan ama onunla birlikte hareket etmesi gerekenler: üst / alt simgeler ve
    // PDFium'un metnini boş verdiği nesneler (üst üste iki kez basılmış "kalın" yazı, tek bir
    // /ActualText'in devamı, yalnızca boşluk içeren nesneler).
    final extraRemoved = <PdfTextObject>[];
    final following = [...after];
    for (final o in others) {
      final dot = o.direction.dx * dir.dx + o.direction.dy * dir.dy;
      final empty = o.text.trim().isEmpty;
      if (dot < 0.999 || across(o.origin).abs() > (empty ? 0.3 : 0.6) * em) continue;
      if (!empty && (!o.isVisible || o.fontSize > 1.05 * em)) continue;
      final start = along(o.origin);
      if (start > lineEnd + 0.3 * em) continue;
      final end = endOf(o);
      if (empty && (start + end) / 2 > -0.2 * em && (start + end) / 2 < removedEnd) {
        extraRemoved.add(o);
      } else if (start > removedEnd - 0.15 * em) {
        following.add(o);
      }
    }
    following.sort((a, b) => along(a.origin).compareTo(along(b.origin)));

    final source = native[style.index]!;
    final font = _p.FPDFTextObj_GetFont(source.handle);
    final used = usedChars[style.fontKey] ?? const <int>{};
    final removedTexts = [
      for (final o in [...removed, ...extraRemoved])
        RemovedText(
          native[o.index]!.ordinal,
          widths: _widthsOf(native[o.index]!, chars),
          inkEnd: o.text.trim().isEmpty ? double.negativeInfinity : endOf(o),
        ),
    ];
    final followingTexts = [for (final o in following) FollowingText(native[o.index]!.ordinal, along(o.origin), endOf(o))];
    TextLinePatch build(int id, _Created created, {KeptText head = KeptText.none, KeptText tail = KeptText.none}) =>
        TextLinePatch(
          id: id,
          removed: removedTexts,
          head: head,
          tail: tail,
          pieces: created.pieces,
          trailingGap: created.trailingGap,
          following: followingTexts,
          gapEnd: plan.closesGap && after.isNotEmpty ? along(after.first.origin) : null,
          fallbackFont: created.fallback,
          bold: created.fallback && style.bold,
          shear: created.fallback && style.italic ? 0.2126 : 0,
        );

    final result = <TextLinePatch>[];
    final text = chars[source.handle.address];
    if (plan.first == plan.last && text != null) {
      final id = _nextId++;
      final partial = _writePartial(page, id, source, font, style, text, plan.replacement, used);
      if (partial != null) result.add(build(id, partial.$1, head: partial.$2, tail: partial.$3));
    }
    final id = _nextId++;
    final whole = _write(page, id, source, font, style, plan.replacement, used);
    if (whole != null) result.add(build(id, whole));
    // Yedek fontta da olmayan karakterler kutu olarak çizilip metinden kaybolurdu.
    if (result.isEmpty) throw StateError('$kTextEditGlyphs: "${plan.replacement}"');
    return result;
  }

  /// Nesnenin ortak başını ve sonunu koruyup yalnızca arasını yazar. Yedek font gerekiyorsa
  /// bölge kelime sınırlarına genişler (tek kelimede iki yazı tipi karışmasın).
  (_Created, KeptText, KeptText)? _writePartial(
    FPDF_PAGE page,
    int id,
    _Native source,
    FPDF_FONT font,
    PdfTextObject style,
    ObjectText old,
    String replacement,
    Set<int> used,
  ) {
    final before = old.runes;
    final now = replacement.runes.toList();
    var head = 0;
    while (head < before.length && head < now.length && before[head] == now[head]) {
      head++;
    }
    var tail = 0;
    final maxTail = math.min(before.length, now.length) - head;
    while (tail < maxTail && before[before.length - 1 - tail] == now[now.length - 1 - tail]) {
      tail++;
    }
    KeptText kept(int from, int to, {required bool isHead}) {
      if (from >= to) return KeptText.none;
      var codes = 0;
      for (var i = from; i < to; i++) {
        if (!old.gaps.contains(i)) codes++;
      }
      return KeptText(codes, old.gaps.contains(isHead ? to - 1 : from));
    }

    String middle() => String.fromCharCodes(now.sublist(head, now.length - tail));
    var created = _write(page, id, source, font, style, middle(), used, allowFallback: false);
    if (created == null) {
      while (head > 0 && before[head - 1] != 0x20) {
        head--;
      }
      while (tail > 0 && before[before.length - tail] != 0x20) {
        tail--;
      }
      created = _write(page, id, source, font, style, middle(), used);
    }
    if (created == null) return null;
    return (created, kept(0, head, isHead: true), kept(before.length - tail, before.length, isHead: false));
  }

  /// Nesnenin kodu olan karakterlerinin genişlikleri (kullanıcı uzayı); okunamazsa boş liste.
  List<double> _widthsOf(_Native source, Map<int, ObjectText> chars) {
    final text = chars[source.handle.address];
    final font = _p.FPDFTextObj_GetFont(source.handle);
    if (font == ffi.nullptr || text == null) return const [];
    final widths = [
      for (final (i, rune) in text.runes.indexed)
        if (!text.gaps.contains(i)) _glyphWidth(font, rune, source.ref),
    ];
    return widths.contains(null) ? const [] : widths.cast<double>();
  }

  double? _glyphWidth(FPDF_FONT font, int rune, NativeTextRef ref) {
    final width = calloc<ffi.Float>();
    try {
      if (_p.FPDFFont_GetGlyphWidth(font, rune, ref.size, width) == 0) return null;
      return width.value * math.sqrt(ref.a * ref.a + ref.b * ref.b);
    } finally {
      calloc.free(width);
    }
  }

  /// Yeni metni işaretli nesneler olarak sayfanın sonuna ekler: önce özgün fontla (boşluk
  /// glifi yoksa kelime kelime), olmazsa yedek fontla. Yazılamıyorsa `null`.
  _Created? _write(
    FPDF_PAGE page,
    int id,
    _Native source,
    FPDF_FONT original,
    PdfTextObject style,
    String text,
    Set<int> used, {
    bool allowFallback = true,
  }) {
    if (text.isEmpty) return const _Created([], 0, fallback: false);
    final spaceGap = 0.28 * style.fontSize;
    if (original != ffi.nullptr) {
      final embedded = _p.FPDFFont_GetIsEmbedded(original) == 1;
      // Alt kümelenmiş gömülü fontta yalnızca bu sayfada zaten çizilmiş harflerin glifi kesin vardır.
      final known = !embedded || text.runes.every((r) => _isSpace(r) || used.contains(r));
      if (known) {
        for (final words in const [false, true]) {
          final created = _layout(page, id, original, source, text, spaceGap, words: words, fallback: false);
          if (created != null) return created;
        }
      }
    }
    if (!allowFallback) return null;
    final fallback = _fallbackFont();
    if (fallback == null || fallback == ffi.nullptr) throw StateError('Yedek font yüklenemedi');
    return _layout(page, id, fallback, source, text, spaceGap, words: false, fallback: true);
  }

  /// Metni [font] ile yazar; aynı Unicode metin olarak geri okunmuyorsa geri alıp `null` döner.
  _Created? _layout(
    FPDF_PAGE page,
    int id,
    FPDF_FONT font,
    _Native source,
    String text,
    double spaceGap, {
    required bool words,
    required bool fallback,
  }) {
    final m = source.ref;
    final up = math.sqrt(m.c * m.c + m.d * m.d);
    final pieces = <TextPiece>[];
    final objects = <FPDF_PAGEOBJECT>[];
    var gap = 0.0;
    var ok = true;
    for (final (i, word) in (words ? text.split(' ') : [text]).indexed) {
      if (words && i > 0) gap += spaceGap;
      if (word.isEmpty) continue;
      final runes = word.runes.toList();
      final widths = [for (final rune in runes) _glyphWidth(font, rune, m)];
      final obj = _p.FPDFPageObj_CreateTextObj(_doc, font, m.size);
      if (obj == ffi.nullptr || widths.contains(null)) {
        if (obj != ffi.nullptr) _p.FPDFPageObj_Destroy(obj);
        ok = false;
        break;
      }
      final wide = toWide(word);
      final set = _p.FPDFText_SetText(obj, wide) != 0;
      calloc.free(wide);
      // Yalnızca kodları alınacak geçici nesne: özgün metinle "yinelenen" sayılmasın diye
      // sayfanın uzağına, her düzenleme ayrı bir satıra konur.
      final far = 20000.0 + id * 500 + i * 20;
      final placed = calloc<FS_MATRIX>();
      placed.ref
        ..a = m.a
        ..b = m.b
        ..c = m.c
        ..d = m.d
        ..e = m.e + (up > 0 ? m.c / up * far : 0)
        ..f = m.f + (up > 0 ? m.d / up * far : far);
      _p.FPDFPageObj_SetMatrix(obj, placed);
      calloc.free(placed);
      _mark(obj, id, pieces.length);
      if (!set || _p.FPDFPage_InsertObject(page, obj) == 0) {
        _p.FPDFPageObj_Destroy(obj);
        ok = false;
        break;
      }
      objects.add(obj);
      pieces.add(
        TextPiece(
          part: pieces.length,
          widths: widths.cast<double>(),
          spaces: [for (final (k, r) in runes.indexed) if (r == 0x20) k],
          gapBefore: gap,
        ),
      );
      gap = 0;
    }
    if (ok && _readsBack(page, objects, text, strict: !words)) return _Created(pieces, gap, fallback: fallback);
    for (final obj in objects) {
      if (_p.FPDFPage_RemoveObject(page, obj) != 0) _p.FPDFPageObj_Destroy(obj);
    }
    return null;
  }

  void _mark(FPDF_PAGEOBJECT obj, int id, int part) {
    final name = kTextEditMark.toNativeUtf8();
    final mark = _p.FPDFPageObj_AddMark(obj, name.cast());
    calloc.free(name);
    if (mark == ffi.nullptr) return;
    for (final (key, value) in [('Id', id), ('Part', part)]) {
      final keyBytes = key.toNativeUtf8();
      _p.FPDFPageObjMark_SetIntParam(_doc, obj, mark, keyBytes.cast(), value);
      calloc.free(keyBytes);
    }
  }

  /// Yazılan metin aynı Unicode metin olarak geri okunuyor mu? (Font kodlaması harfi
  /// karşılayamıyorsa çöp çıkar.) [strict]: boşluklar da gerçekten okunmalı (alt küme
  /// fontlarda boşluk glifi olmayabilir; yerine kutu çizilirdi).
  bool _readsBack(FPDF_PAGE page, List<FPDF_PAGEOBJECT> objects, String text, {required bool strict}) {
    final textPage = _p.FPDFText_LoadPage(page);
    if (textPage == ffi.nullptr) return false;
    try {
      final texts = readObjectTexts(textPage);
      final got = String.fromCharCodes([
        for (final o in objects)
          if (texts[o.address] case final text?)
            for (final (i, rune) in text.runes.indexed)
              if (!text.gaps.contains(i)) rune,
      ]);
      String normal(String s) => s.replaceAll(RegExp(r'[\s\u00A0]'), strict ? ' ' : '');
      return normal(got) == normal(text);
    } finally {
      _p.FPDFText_ClosePage(textPage);
    }
  }

  static bool _isSpace(int rune) => rune == 0x20 || rune == 0xA0 || rune == 0x09;
}

/// Sayfadaki metin nesnesi: tutamaç, metin nesneleri arasındaki sırası, dönüşümü.
class _Native {
  _Native(this.handle, this.ordinal, this.ref);

  final FPDF_PAGEOBJECT handle;
  final int ordinal;
  final NativeTextRef ref;
}

class _Created {
  const _Created(this.pieces, this.trailingGap, {required this.fallback});

  final List<TextPiece> pieces;

  /// Glifi yazılmayan sondaki boşlukların genişliği (kullanıcı uzayı).
  final double trailingGap;
  final bool fallback;
}

/// Hata iletisi metin düzenlemesi uyuşmazlığı mı?
bool isTextEditMismatch(String error) => error.contains(kTextEditMismatch);

/// Hata iletisi yazılamayan karakter mi?
bool isTextEditGlyphs(String error) => error.contains(kTextEditGlyphs);
