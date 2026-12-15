import 'dart:ffi' as ffi;
import 'dart:math' as math;
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:pdfium_flutter/pdfium_flutter.dart';

import '../export/export_plan.dart';
import '../text_lines.dart';
import 'native_util.dart';
import 'text_objects_native.dart';

/// Düzenlenen metin belgede bulunamadığında (dosya değişmiş) hata iletisinin öneki.
const kTextEditMismatch = 'TextEditMismatch';

/// Sayfadaki özgün metin satırlarını yeniden yazar ("gerçek satır düzenleme").
///
/// Her satırda yalnızca değişen biçim grupları (aynı font / boyut / renk) kaldırılır,
/// yerine yeni metin AYNI konum, dönüşüm, boyut ve renkle yazılır; satırın sonraki
/// grupları genişlik farkı kadar kayar. Font: yeni metnin tüm harfleri özgün (gömülü,
/// çoğunlukla alt kümelenmiş) fontta bu sayfada zaten kullanılmışsa ve geri okuma
/// doğrulanırsa özgün font; değilse gömülü Unicode font (Noto Sans). Paragraf yeniden
/// akıtılmaz.
///
/// YALNIZCA PDFium worker isolate'inde.
class TextReplacer {
  TextReplacer(this._doc, this._fallbackFont);

  final FPDF_DOCUMENT _doc;
  final FPDF_FONT? Function() _fallbackFont;

  PDFium get _p => pdfium;

  /// Düzenlemeleri uygular; içerik değiştiyse `true`. Hedef nesneler bulunamazsa
  /// [kTextEditMismatch] önekli [StateError] atar (yanlış metni silmektense kaydetmez).
  bool apply(FPDF_PAGE page, List<ReplaceLineOp> edits, {required double left, required double top}) {
    final objects = readPageTextObjects(page, left: left, top: top);
    final handles = {for (final o in objects) o.index: _p.FPDFPage_GetObject(page, o.index)};
    final usedChars = <int, Set<int>>{};
    for (final o in objects) {
      usedChars.putIfAbsent(o.fontKey, () => <int>{}).addAll(o.text.runes);
    }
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
    for (final (line, plan) in jobs) {
      _applyEdit(page, line, plan, handles, usedChars);
    }
    return jobs.isNotEmpty;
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

  void _applyEdit(
    FPDF_PAGE page,
    PdfTextLine line,
    TextLineEdit plan,
    Map<int, FPDF_PAGEOBJECT> handles,
    Map<int, Set<int>> usedChars,
  ) {
    final firstObj = line.runs[plan.firstRun].first;
    final lastObj = line.runs[plan.lastRun].last;
    final removed = line.objects.sublist(firstObj, lastObj + 1);
    final following = line.objects.sublist(lastObj + 1);
    final style = line.objects[firstObj];
    final styleHandle = handles[style.index]!;
    final dir = style.direction;
    double along(Offset p) => (p - style.origin).dx * dir.dx + (p - style.origin).dy * dir.dy;
    double endOf(Rect b) => [for (final c in [b.topLeft, b.topRight, b.bottomLeft, b.bottomRight]) along(c)].reduce(math.max);
    final oldEnd = removed.map((o) => endOf(o.bounds)).reduce(math.max);

    var newEnd = 0.0; // metin silindiyse sonraki gruplar bu grubun başına kayar
    if (plan.replacement.trim().isNotEmpty) {
      newEnd = _writeReplacement(page, styleHandle, style, plan.replacement, usedChars[style.fontKey] ?? const {});
    }
    final delta = newEnd - oldEnd;
    if (delta.abs() > 0.01) {
      // Sayfa uzayı (y aşağı) → PDF uzayı (y yukarı)
      final dx = delta * dir.dx;
      final dy = -delta * dir.dy;
      for (final o in following) {
        _p.FPDFPageObj_Transform(handles[o.index]!, 1, 0, 0, 1, dx, dy);
      }
    }
    for (final o in removed) {
      final handle = handles[o.index]!;
      if (_p.FPDFPage_RemoveObject(page, handle) != 0) _p.FPDFPageObj_Destroy(handle);
    }
  }

  /// Yeni metni özgün nesnenin yerine (aynı z-sırasında) yazar; satır boyunca bitişini
  /// (özgün başlangıca göre, punto) döndürür.
  double _writeReplacement(FPDF_PAGE page, FPDF_PAGEOBJECT source, PdfTextObject style, String text, Set<int> used) {
    final size = calloc<ffi.Float>();
    final matrix = calloc<FS_MATRIX>();
    try {
      _p.FPDFTextObj_GetFontSize(source, size);
      _p.FPDFPageObj_GetMatrix(source, matrix);
      final original = _p.FPDFTextObj_GetFont(source);
      if (original != ffi.nullptr) {
        final embedded = _p.FPDFFont_GetIsEmbedded(original) == 1;
        // Alt kümelenmiş gömülü fontta yalnızca bu sayfada zaten çizilmiş harflerin glifi kesin vardır.
        final known = !embedded || text.runes.every((r) => _isSpace(r) || used.contains(r));
        if (known) {
          final created = _layout(page, original, source, style, size.value, matrix.ref, text, synthetic: false);
          if (created != null) {
            if (_readsBack(page, created.objects, text)) return created.end;
            for (final obj in created.objects) {
              if (_p.FPDFPage_RemoveObject(page, obj) != 0) _p.FPDFPageObj_Destroy(obj);
            }
          }
        }
      }
      final fallback = _fallbackFont();
      if (fallback == null || fallback == ffi.nullptr) throw StateError('Yedek font yüklenemedi');
      final created = _layout(page, fallback, source, style, size.value, matrix.ref, text, synthetic: true);
      if (created == null) throw StateError('Metin nesnesi oluşturulamadı');
      return created.end;
    } finally {
      calloc.free(size);
      calloc.free(matrix);
    }
  }

  /// Metni [font] ile, kaynağın dönüşümüyle yazar. Fontun boşluk karakteri güvenilmezse
  /// (alt küme fontlarda çoğu zaman genişliği 0) kelimeler ayrı nesneler olarak dizilir.
  ({List<FPDF_PAGEOBJECT> objects, double end})? _layout(
    FPDF_PAGE page,
    FPDF_FONT font,
    FPDF_PAGEOBJECT source,
    PdfTextObject style,
    double rawSize,
    FS_MATRIX m,
    String text, {
    required bool synthetic,
  }) {
    final width = calloc<ffi.Float>();
    final quad = calloc<FS_QUADPOINTSF>();
    final created = <FPDF_PAGEOBJECT>[];
    try {
      final spaceOk = _p.FPDFFont_GetGlyphWidth(font, 0x20, rawSize, width) != 0 && width.value > 0.1 * rawSize;
      final pieces = spaceOk ? [text] : text.split(' ');
      // PDF uzayında satır yönü (birim) ve özgün başlangıç
      final axis = math.sqrt(m.a * m.a + m.b * m.b);
      final ux = m.a / axis;
      final uy = m.b / axis;
      final spaceAdvance = 0.28 * style.fontSize;
      // Yedek font yalnızca normal kalınlıkta: özgün kalın / italikse yapay olarak verilir
      // (kalın: aynı renkte ince kontur; italik: 12° eğme).
      final fakeBold = synthetic && style.bold && style.renderMode == 0;
      final shear = synthetic && style.italic ? 0.2126 : 0.0;
      var insertAt = _indexOf(page, source);
      var cursor = 0.0;
      var end = 0.0;
      for (final piece in pieces) {
        if (piece.isEmpty) {
          cursor += spaceAdvance;
          continue;
        }
        final obj = _p.FPDFPageObj_CreateTextObj(_doc, font, rawSize);
        if (obj == ffi.nullptr) return null;
        final wide = toWide(piece);
        final ok = _p.FPDFText_SetText(obj, wide) != 0;
        calloc.free(wide);
        if (!ok) {
          _p.FPDFPageObj_Destroy(obj);
          return null;
        }
        final placed = calloc<FS_MATRIX>();
        placed.ref
          ..a = m.a
          ..b = m.b
          ..c = m.c + m.a * shear
          ..d = m.d + m.b * shear
          ..e = m.e + ux * cursor
          ..f = m.f + uy * cursor;
        _p.FPDFPageObj_SetMatrix(obj, placed);
        calloc.free(placed);
        _copyStyle(source, obj);
        if (fakeBold) _embolden(obj, style);
        final inserted = insertAt >= 0
            ? _p.FPDFPage_InsertObjectAtIndex(page, obj, insertAt) != 0
            : _p.FPDFPage_InsertObject(page, obj) != 0;
        if (!inserted) {
          _p.FPDFPageObj_Destroy(obj);
          return null;
        }
        if (insertAt >= 0) insertAt++;
        created.add(obj);
        // Ölçüm: döndürülmüş sınırların satır yönündeki en uzak noktası
        var pieceEnd = cursor;
        if (_p.FPDFPageObj_GetRotatedBounds(obj, quad) != 0) {
          final q = quad.ref;
          for (final (x, y) in [(q.x1, q.y1), (q.x2, q.y2), (q.x3, q.y3), (q.x4, q.y4)]) {
            pieceEnd = math.max(pieceEnd, (x - m.e) * ux + (y - m.f) * uy);
          }
        }
        end = math.max(end, pieceEnd);
        cursor = pieceEnd + spaceAdvance;
      }
      return (objects: created, end: end);
    } finally {
      calloc.free(width);
      calloc.free(quad);
    }
  }

  /// Yapay kalın: dolgu + aynı renkte kontur (kalınlık yazı boyutunun %3'ü).
  void _embolden(FPDF_PAGEOBJECT obj, PdfTextObject style) {
    final c = style.color;
    _p.FPDFPageObj_SetStrokeColor(obj, (c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF, (c >> 24) & 0xFF);
    _p.FPDFPageObj_SetStrokeWidth(obj, 0.03 * style.fontSize);
    _p.FPDFTextObj_SetTextRenderMode(obj, FPDF_TEXT_RENDERMODE.FPDF_TEXTRENDERMODE_FILL_STROKE);
  }

  int _indexOf(FPDF_PAGE page, FPDF_PAGEOBJECT obj) {
    final count = _p.FPDFPage_CountObjects(page);
    for (var i = 0; i < count; i++) {
      if (_p.FPDFPage_GetObject(page, i) == obj) return i;
    }
    return -1;
  }

  /// Yazılan metin aynı Unicode metin olarak geri okunuyor mu? (Font kodlaması harfi
  /// karşılayamıyorsa çöp çıkar; o zaman yedek fonta geçilir.)
  bool _readsBack(FPDF_PAGE page, List<FPDF_PAGEOBJECT> objects, String text) {
    final textPage = _p.FPDFText_LoadPage(page);
    if (textPage == ffi.nullptr) return false;
    try {
      final got = objects.map((o) => readWide((b, l) => _p.FPDFTextObj_GetText(o, textPage, b, l))).join();
      return _stripSpaces(got) == _stripSpaces(text);
    } finally {
      _p.FPDFText_ClosePage(textPage);
    }
  }

  static String _stripSpaces(String s) => s.replaceAll(RegExp(r'\s+'), '');

  static bool _isSpace(int rune) => rune == 0x20 || rune == 0xA0 || rune == 0x09;

  /// Dolgu / kontur rengi, kontur kalınlığı, çizim modu ve işaretli içerik (etiketli PDF:
  /// MCID) özgün nesneden kopyalanır.
  void _copyStyle(FPDF_PAGEOBJECT from, FPDF_PAGEOBJECT to) {
    final c = calloc<ffi.UnsignedInt>(4);
    final w = calloc<ffi.Float>();
    try {
      if (_p.FPDFPageObj_GetFillColor(from, c, c + 1, c + 2, c + 3) != 0) {
        _p.FPDFPageObj_SetFillColor(to, c[0], c[1], c[2], c[3]);
      }
      final mode = _p.FPDFTextObj_GetTextRenderMode(from).value;
      final stroked = mode == 1 || mode == 2 || mode == 5 || mode == 6;
      if (stroked) {
        if (_p.FPDFPageObj_GetStrokeColor(from, c, c + 1, c + 2, c + 3) != 0) {
          _p.FPDFPageObj_SetStrokeColor(to, c[0], c[1], c[2], c[3]);
        }
        if (_p.FPDFPageObj_GetStrokeWidth(from, w) != 0) _p.FPDFPageObj_SetStrokeWidth(to, w.value);
      }
      // Kırpma modları (4-7) yeni nesneye taşınmaz: yalnızca görünür kısım.
      final visible = mode >= 4 && mode <= 6 ? mode - 4 : (mode <= 2 ? mode : 0);
      if (visible != 0) _p.FPDFTextObj_SetTextRenderMode(to, FPDF_TEXT_RENDERMODE.fromValue(visible));
    } finally {
      calloc.free(c);
      calloc.free(w);
    }
    _copyMarks(from, to);
  }

  void _copyMarks(FPDF_PAGEOBJECT from, FPDF_PAGEOBJECT to) {
    final count = _p.FPDFPageObj_CountMarks(from);
    final out = calloc<ffi.UnsignedLong>();
    final intValue = calloc<ffi.Int>();
    try {
      for (var i = 0; i < count; i++) {
        final mark = _p.FPDFPageObj_GetMark(from, i);
        if (mark == ffi.nullptr) continue;
        final name = _readMarkString((b, l) => _p.FPDFPageObjMark_GetName(mark, b, l, out), out);
        if (name.isEmpty) continue;
        final nameBytes = name.toNativeUtf8();
        final copy = _p.FPDFPageObj_AddMark(to, nameBytes.cast());
        calloc.free(nameBytes);
        if (copy == ffi.nullptr) continue;
        final params = _p.FPDFPageObjMark_CountParams(mark);
        for (var k = 0; k < params; k++) {
          final key = _readMarkString((b, l) => _p.FPDFPageObjMark_GetParamKey(mark, k, b, l, out), out);
          if (key.isEmpty) continue;
          final keyBytes = key.toNativeUtf8();
          try {
            final type = _p.FPDFPageObjMark_GetParamValueType(mark, keyBytes.cast());
            if (type == FPDF_OBJECT_NUMBER) {
              if (_p.FPDFPageObjMark_GetParamIntValue(mark, keyBytes.cast(), intValue) != 0) {
                _p.FPDFPageObjMark_SetIntParam(_doc, to, copy, keyBytes.cast(), intValue.value);
              }
            } else if (type == FPDF_OBJECT_STRING || type == FPDF_OBJECT_NAME) {
              final value = _readMarkString(
                (b, l) => _p.FPDFPageObjMark_GetParamStringValue(mark, keyBytes.cast(), b, l, out),
                out,
              );
              // Yalnızca ASCII (bayt dizesi olarak güvenle yazılabilen) değerler.
              if (value.codeUnits.every((u) => u < 0x80)) {
                final valueBytes = value.toNativeUtf8();
                _p.FPDFPageObjMark_SetStringParam(_doc, to, copy, keyBytes.cast(), valueBytes.cast());
                calloc.free(valueBytes);
              }
            }
          } finally {
            calloc.free(keyBytes);
          }
        }
      }
    } finally {
      calloc.free(out);
      calloc.free(intValue);
    }
  }

  /// "Tampon + gereken uzunluk" biçimli işaret dizesi (UTF-16LE) okuyucu.
  static String _readMarkString(
    int Function(ffi.Pointer<FPDF_WCHAR> buffer, int length) read,
    ffi.Pointer<ffi.UnsignedLong> out,
  ) {
    out.value = 0;
    if (read(ffi.nullptr, 0) == 0 || out.value <= 2) return '';
    final needed = out.value;
    final buffer = calloc<ffi.Uint8>(needed);
    try {
      if (read(buffer.cast(), needed) == 0) return '';
      final units = buffer.cast<ffi.Uint16>().asTypedList(needed ~/ 2);
      final end = units.indexOf(0);
      return String.fromCharCodes(end < 0 ? units : units.sublist(0, end));
    } finally {
      calloc.free(buffer);
    }
  }
}

/// Hata iletisi metin düzenlemesi uyuşmazlığı mı?
bool isTextEditMismatch(String error) => error.contains(kTextEditMismatch);
