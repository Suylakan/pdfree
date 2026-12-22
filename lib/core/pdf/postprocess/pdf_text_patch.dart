import 'dart:math' as math;
import 'dart:typed_data';

import 'pdf_content_ops.dart';
import 'pdf_content_scan.dart';
import 'pdf_document.dart';
import 'pdf_objects.dart';
import 'pdf_rewriter.dart';
import 'pdf_writer.dart';

/// Özgün metin düzenlemelerini sayfanın içerik akışına YERİNDE uygular.
///
/// PDFium'a var olan nesneleri sildirip akışı yeniden ürettirmek sayfanın geri kalanını
/// bozuyor (CMYK / ICC renkler siyaha döner, degradeler ve satır içi resimler kaybolur…).
/// Bu yüzden PDFium yalnızca YENİ metni işaretli nesneler olarak sayfanın sonuna ekler
/// (ayrı bir akış); burada kodları alınıp özgün metnin yerine konur. Akışın geri kalanı
/// bayt bayt aynı kalır; renk, saydamlık, kırpma ve etiketler (MCID) kendiliğinden korunur.

/// Yeni metin nesnelerinin içerik işareti: `/PDFreeEdit <</Id n /Part k>> BDC … EMC`.
const kTextEditMark = 'PDFreeEdit';

/// PDFium'un gördüğü bir metin nesnesi: dönüşümü (PDF kullanıcı uzayı) ve ham yazı boyutu.
class NativeTextRef {
  const NativeTextRef(this.a, this.b, this.c, this.d, this.e, this.f, this.size);

  final double a;
  final double b;
  final double c;
  final double d;
  final double e;
  final double f;
  final double size;
}

/// Kaldırılacak metin nesnesi.
class RemovedText {
  const RemovedText(this.ordinal, {this.widths = const [], this.inkEnd = 0});

  /// Sayfadaki metin nesneleri arasındaki sırası ([PageTextPatch.texts]).
  final int ordinal;

  /// Karakterlerinin doğal genişlikleri (kullanıcı uzayı; harf / kelime aralığı hariç).
  final List<double> widths;

  /// Mürekkebinin satır boyunca bitişi (ilk kaldırılan nesnenin başlangıcına göre).
  final double inkEnd;
}

/// Yeni metnin bir parçası. Boşluk glifi olmayan fontlarda her kelime ayrı parçadır.
class TextPiece {
  const TextPiece({required this.part, required this.widths, required this.spaces, this.gapBefore = 0});

  /// İşaretteki parça numarası.
  final int part;

  /// Karakterlerin doğal genişlikleri (kullanıcı uzayı).
  final List<double> widths;

  /// Metindeki boşlukların karakter dizinleri.
  final List<int> spaces;

  /// Önceki parçanın bitişinden uzaklık (kullanıcı uzayı).
  final double gapBefore;
}

/// Nesnenin korunan başı ya da sonu.
class KeptText {
  const KeptText(this.codes, this.gap);

  static const none = KeptText(0, false);

  /// Korunan karakter kodu sayısı.
  final int codes;

  /// Değişen bölgeye bakan uçtaki kelime aralığı (TJ kerning'i) da korunuyor mu?
  final bool gap;

  bool get isEmpty => codes == 0;
}

/// Satırda düzenlemeden sonra gelen, kayabilecek nesne.
class FollowingText {
  const FollowingText(this.ordinal, this.start, this.end);

  final int ordinal;

  /// Satır boyunca başlangıcı ve bitişi (ilk kaldırılan nesnenin başlangıcına göre).
  final double start;
  final double end;
}

/// Bir satır düzenlemesinin akışa uygulanacak hâli.
class TextLinePatch {
  const TextLinePatch({
    required this.id,
    required this.removed,
    required this.pieces,
    required this.trailingGap,
    required this.following,
    this.head = KeptText.none,
    this.tail = KeptText.none,
    this.gapEnd,
    this.fallbackFont = false,
    this.bold = false,
    this.shear = 0,
  });

  final int id;

  /// Kaldırılanlar; ilki yeni metnin yerini ve biçimini belirler.
  final List<RemovedText> removed;

  /// İlk kaldırılan nesnenin aynen korunan başı ve sonu; [pieces] aralarına girer.
  final KeptText head;
  final KeptText tail;
  final List<TextPiece> pieces;

  /// Son parçadan sonraki boşluğun genişliği (glifi yazılmayan sondaki boşluklar).
  final double trailingGap;

  /// Satır boyunca sıralı.
  final List<FollowingText> following;

  /// Düzenleme, sonraki nesneyle aradaki boşluğu da kapsıyorsa boşluğun bitişi.
  final double? gapEnd;

  /// Yeni metin gömülü yedek fontla mı yazıldı? (Değilse özgün font.)
  final bool fallbackFont;

  /// Yedek fontta yapay kalın (kontur) ve italik (eğme).
  final bool bold;
  final double shear;
}

/// Bir çıktı sayfasının düzenlemeleri.
class PageTextPatch {
  const PageTextPatch({required this.pageIndex, required this.texts, required this.edits});

  final int pageIndex;

  /// Sayfanın özgün üst düzey metin nesneleri, içerik sırasıyla.
  final List<NativeTextRef> texts;

  /// Her düzenlemenin uygulanabilecek hâlleri, tercih sırasıyla.
  final List<List<TextLinePatch>> edits;
}

/// Sayfanın içerik akışı güvenle düzenlenemiyor (PDFium'un gördüğüyle eşleşmiyor ya da
/// anlaşılamıyor). Yanlış metni silmektense kaydetme durdurulur.
class TextPatchException extends PdfRewriteException {
  const TextPatchException(this.pageIndex, super.message);

  final int pageIndex;

  @override
  String toString() => 'TextPatchException(sayfa ${pageIndex + 1}): $message';
}

/// [patches] düzenlemelerini [doc] belgesine uygular. [pages]: sayfa sırasıyla nesne numaraları.
void applyTextPatches(PdfInputDocument doc, List<int> pages, List<PageTextPatch> patches) {
  for (final patch in patches) {
    try {
      if (patch.pageIndex >= pages.length) throw const PdfFormatException('Sayfa bulunamadı');
      _PagePatcher(doc, pages[patch.pageIndex], patch).run();
    } on TextPatchException {
      rethrow;
    } on PdfFormatException catch (e) {
      throw TextPatchException(patch.pageIndex, e.message);
    } on ContentScanException catch (e) {
      throw TextPatchException(patch.pageIndex, e.message);
    }
  }
}

/// PDF dönüşüm matrisi [a b c d e f] (satır vektörü).
class _Mat {
  const _Mat(this.a, this.b, this.c, this.d, this.e, this.f);

  static const identity = _Mat(1, 0, 0, 1, 0, 0);

  final double a;
  final double b;
  final double c;
  final double d;
  final double e;
  final double f;

  /// Önce `this`, sonra [o].
  _Mat then(_Mat o) => _Mat(
    a * o.a + b * o.c,
    a * o.b + b * o.d,
    c * o.a + d * o.c,
    c * o.b + d * o.d,
    e * o.a + f * o.c + o.e,
    e * o.b + f * o.d + o.f,
  );

  (double, double) apply(double x, double y) => (x * a + y * c + e, x * b + y * d + f);

  _Mat? inverse() {
    final det = a * d - b * c;
    if (det.abs() < 1e-12) return null;
    return _Mat(d / det, -b / det, -c / det, a / det, (c * f - d * e) / det, (b * e - a * f) / det);
  }
}

/// Renk ayarlayan operatör: işlenenlerinin ham metni ve adı.
typedef _ColorOp = (String args, String op);

class _GState {
  _Mat ctm = _Mat.identity;
  String? font;
  double size = 0;
  double charSpace = 0;
  double wordSpace = 0;
  double scale = 1;
  double leading = 0;
  double rise = 0;
  int renderMode = 0;
  double lineWidth = 1;
  String dash = '[] 0';
  List<_ColorOp> fill = const [('0', 'g')];
  List<_ColorOp> stroke = const [('0', 'G')];

  _GState copy() => _GState()
    ..ctm = ctm
    ..font = font
    ..size = size
    ..charSpace = charSpace
    ..wordSpace = wordSpace
    ..scale = scale
    ..leading = leading
    ..rise = rise
    ..renderMode = renderMode
    ..lineWidth = lineWidth
    ..dash = dash
    ..fill = fill
    ..stroke = stroke;
}

/// Açık işaretli içerik (BDC … EMC).
class _Mark {
  _Mark(this.op);

  final ContentOp op;
}

/// Metin üreten bir gösterim operatörü ve o andaki durum.
class _Show {
  _Show(this.op, this.state, this.lineMatrix, this.parts, this.leading, this.marks);

  final ContentOp op;
  final _GState state;

  /// Satır matrisi (Tlm): T*, Td bunu temel alır; genişliklerden bağımsızdır.
  final _Mat lineMatrix;

  /// Dize ve sayılar (TJ dizisi; Tj'de tek dize).
  final List<Object> parts;

  /// İlk dizeden önceki kerning'in metin uzayındaki ilerlemesi.
  final double leading;
  final List<_Mark> marks;

  /// Satır başına (Tlm) göre başlangıç biliniyor mu (araya başka metin girmedi)?
  double? knownX;

  /// Önceki gösterimin bittiği yerden devam ediyorsa: aradaki sayısal ilerleme.
  double? sincePrevious;
}

class _PagePatcher {
  _PagePatcher(this.doc, this.pageNum, this.patch);

  final PdfInputDocument doc;
  final int pageNum;
  final PageTextPatch patch;

  late final PdfDict page;
  late final Uint8List data;
  final List<_Show> shows = [];

  /// (Id, Part) → yeni metnin fontu ve kodları.
  final Map<(int, int), (String font, Uint8List codes)> _created = {};

  /// Silinecek işaretli bölgeler (PDFium'un eklediği geçici nesneler).
  final List<(int, int)> _temporary = [];

  /// Akıştaki değişiklikler: [başlangıç, bitiş) → yeni metin.
  final Map<int, (int, String)> _edits = {};

  Never _fail(String message) => throw TextPatchException(patch.pageIndex, message);

  void run() {
    page = doc.resolveDict(PdfRef(pageNum, doc.genOf(pageNum))) ?? _fail('Sayfa okunamadı');
    data = _content();
    _interpret();
    _verify();
    for (final candidates in patch.edits) {
      _applyLine(candidates.firstWhere(_applies, orElse: () => _fail('Karakter kodları eşleşmiyor')));
    }
    for (final (start, end) in _temporary) {
      _edit(start, end, '');
    }
    page['Contents'] = doc.addStream(_rebuild());
  }

  // ------------------------------------------------------------------ Okuma

  Uint8List _content() {
    final contents = doc.resolve(page['Contents']);
    final streams = <PdfStream>[
      if (contents is PdfStream) contents,
      if (contents is List)
        for (final c in contents)
          if (doc.resolve(c) case final PdfStream s) s,
    ];
    final out = BytesBuilder(copy: false);
    for (final s in streams) {
      out
        ..add(doc.decodeContent(s))
        ..addByte(0x0A);
    }
    return out.takeBytes();
  }

  /// Sayfanın (ya da atalarının) kaynak sözlüğünden bir girdi.
  PdfDict? _resource(String category, String name) {
    PdfDict? node = page;
    for (var depth = 0; node != null && depth < 64; depth++) {
      if (node.containsKey('Resources')) {
        return doc.resolveDict(doc.resolveDict(doc.resolveDict(node['Resources'])?[category])?[name]);
      }
      node = doc.resolveDict(node['Parent']);
    }
    return null;
  }

  bool _isComposite(String? font) => font != null && _resource('Font', font)?.nameOf('Subtype') == 'Type0';

  bool _isVertical(String? font) =>
      font != null && (_resource('Font', font)?.nameOf('Encoding')?.endsWith('V') ?? false) && _isComposite(font);

  void _interpret() {
    var state = _GState();
    final stack = <(_GState, _Mat, _Mat)>[];
    var tm = _Mat.identity;
    var tlm = _Mat.identity;
    // Tlm'den beri: bilinen ilerleme ya da (metin çizildiyse) son gösterimden beri ilerleme.
    double? known = 0;
    double? since;
    final marks = <_Mark>[];
    int? temporaryStart;
    var temporaryDepth = 0;
    (int, int)? temporaryKey;

    void moveTo(_Mat m) {
      tlm = m;
      tm = m;
      known = 0;
      since = null;
    }

    void newLine(double tx, double ty) => moveTo(_Mat(1, 0, 0, 1, tx, ty).then(tlm));

    void advance(double tx) {
      if (known != null) known = known! + tx;
      if (since != null) since = since! + tx;
    }

    void show(ContentOp op, List<Object> parts) {
      double adjust(Object n) => n is double ? -n / 1000 * state.size * state.scale : 0;
      final firstText = parts.indexWhere((p) => p is PdfString && p.bytes.isNotEmpty);
      if (firstText < 0) {
        // Yalnızca kerning: nesne oluşmaz, konum ilerler.
        for (final part in parts) {
          advance(adjust(part));
        }
        return;
      }
      var leading = 0.0;
      for (var i = 0; i < firstText; i++) {
        leading += adjust(parts[i]);
      }
      if (temporaryKey != null) {
        final string = parts[firstText] as PdfString;
        _created[temporaryKey!] = (state.font ?? '', string.bytes);
      } else {
        shows.add(
          _Show(op, state.copy(), tlm, parts, leading, List.of(marks))
            ..knownX = known == null ? null : known! + leading
            ..sincePrevious = since == null ? null : since! + leading,
        );
      }
      known = null;
      since = 0;
    }

    readContentOps(data, (op) {
      switch (op.name) {
        case 'q':
          stack.add((state.copy(), tm, tlm));
        case 'Q':
          if (stack.isEmpty) return;
          final saved = stack.removeLast();
          state = saved.$1;
          tm = saved.$2;
          tlm = saved.$3;
        case 'cm':
          state.ctm = _matrix(op).then(state.ctm);
        case 'BT':
          moveTo(_Mat.identity);
        case 'Tf':
          final name = op.args.length >= 2 ? op.args[op.args.length - 2] : null;
          state.font = name is PdfName ? name.value : null;
          state.size = op.number(op.args.length - 1);
        case 'Tc':
          state.charSpace = op.number(0);
        case 'Tw':
          state.wordSpace = op.number(0);
        case 'Tz':
          state.scale = op.number(0) / 100;
        case 'TL':
          state.leading = op.number(0);
        case 'Ts':
          state.rise = op.number(0);
        case 'Tr':
          state.renderMode = op.number(0).round();
        case 'Td':
          newLine(op.number(0), op.number(1));
        case 'TD':
          state.leading = -op.number(1);
          newLine(op.number(0), op.number(1));
        case 'Tm':
          moveTo(_matrix(op));
        case 'T*':
          newLine(0, -state.leading);
        case 'Tj':
          show(op, op.args.isEmpty ? const [] : [op.args.last]);
        case 'TJ':
          final array = op.args.isEmpty ? null : op.args.last;
          show(op, array is List<Object> ? array : const []);
        case "'":
          newLine(0, -state.leading);
          show(op, op.args.isEmpty ? const [] : [op.args.last]);
        case '"':
          state.wordSpace = op.number(0);
          state.charSpace = op.number(1);
          newLine(0, -state.leading);
          show(op, op.args.isEmpty ? const [] : [op.args.last]);
        case 'w':
          state.lineWidth = op.number(0);
        case 'd':
          state.dash = _raw(op);
        case 'gs':
          _applyExtGState(state, op);
        case 'g' || 'rg' || 'k':
          state.fill = [(_raw(op), op.name)];
        case 'G' || 'RG' || 'K':
          state.stroke = [(_raw(op), op.name)];
        case 'cs':
          state.fill = [(_raw(op), op.name)];
        case 'CS':
          state.stroke = [(_raw(op), op.name)];
        case 'sc' || 'scn':
          state.fill = [if (state.fill.first.$2 == 'cs') state.fill.first, (_raw(op), op.name)];
        case 'SC' || 'SCN':
          state.stroke = [if (state.stroke.first.$2 == 'CS') state.stroke.first, (_raw(op), op.name)];
        case 'BMC' || 'BDC':
          marks.add(_Mark(op));
          final tag = op.args.isEmpty ? null : op.args.first;
          final props = op.args.isEmpty ? null : op.args.last;
          if (tag == const PdfName(kTextEditMark) && props is PdfDict && temporaryStart == null) {
            int value(String key) => switch (props[key]) {
              final double v => v.round(),
              _ => -1,
            };
            temporaryStart = op.start;
            temporaryDepth = marks.length;
            temporaryKey = (value('Id'), value('Part'));
          }
        case 'EMC':
          if (temporaryStart != null && marks.length == temporaryDepth) {
            _temporary.add((temporaryStart!, op.end));
            temporaryStart = null;
            temporaryKey = null;
          }
          if (marks.isNotEmpty) marks.removeLast();
      }
    });
  }

  static _Mat _matrix(ContentOp op) =>
      _Mat(op.number(0), op.number(1), op.number(2), op.number(3), op.number(4), op.number(5));

  String _raw(ContentOp op) => String.fromCharCodes(data, op.start, op.argsEnd).trim();

  void _applyExtGState(_GState state, ContentOp op) {
    final name = op.args.isEmpty ? null : op.args.last;
    final dict = name is PdfName ? _resource('ExtGState', name.value) : null;
    if (dict == null) return;
    final width = doc.resolve(dict['LW']);
    if (width is num) state.lineWidth = width.toDouble();
    final dash = doc.resolve(dict['D']);
    if (dash is List && dash.length == 2 && dash[0] is List) {
      final array = (dash[0] as List).whereType<num>().map((n) => _num(n.toDouble())).join(' ');
      final phase = dash[1];
      state.dash = '[$array] ${phase is num ? _num(phase.toDouble()) : 0}';
    }
    // Fontu dolaylı nesneyle ayarlar (çok nadir): kaynak adı bilinmediği için düzenlenemez.
    if (dict.containsKey('Font')) state.font = null;
  }

  // ------------------------------------------------------------------ Doğrulama

  /// Akıştaki gösterimler ile PDFium'un metin nesneleri birebir eşleşmeli: sayı, yazı
  /// boyutu, dönüşüm ve (genişliklere bağlı olmayan) konum.
  void _verify() {
    if (shows.length < patch.texts.length) {
      _fail('Metin sayısı tutmuyor (${shows.length} / ${patch.texts.length})');
    }
    // Fazlası yalnızca aynı kaydetmede eklenen (en sondaki) metin kutuları olabilir.
    for (var i = 0; i < patch.texts.length; i++) {
      final s = shows[i];
      final t = patch.texts[i];
      final m = _Mat(s.state.scale, 0, 0, 1, 0, 0).then(s.lineMatrix).then(s.state.ctm);
      final size = [t.a, t.b, t.c, t.d].map((v) => v.abs()).reduce(math.max);
      bool near(double x, double y) => (x - y).abs() <= 2e-3 * size + 1e-6;
      final same = near(m.a, t.a) && near(m.b, t.b) && near(m.c, t.c) && near(m.d, t.d);
      if (!same || (s.state.size - t.size).abs() > 1e-3 * t.size.abs() + 1e-4) _fail('Metin $i farklı biçimde');
      final x = s.knownX;
      if (x != null) {
        final (px, py) = _Mat(1, 0, 0, 1, x, 0).then(s.lineMatrix).then(s.state.ctm).apply(0, s.state.rise);
        final tolerance = 0.1 + 2e-4 * math.max(t.e.abs(), t.f.abs());
        if ((px - t.e).abs() > tolerance || (py - t.f).abs() > tolerance) _fail('Metin $i farklı konumda');
      }
    }
  }

  // ------------------------------------------------------------------ Uygulama

  /// Korunan parça varsa kodların karakterlerle birebir eşleşmesi gerekir (bitişik harf
  /// glifleri tek kodla birden çok karakter verir).
  bool _applies(TextLinePatch line) =>
      (line.head.isEmpty && line.tail.isEmpty) || _advance(line.removed.first) != null;

  void _applyLine(TextLinePatch line) {
    final first = line.removed.first;
    final ref = patch.texts[first.ordinal];
    final show = shows[first.ordinal];
    final state = show.state;
    if (state.font == null) _fail('Font adı bilinmiyor');
    if (_isVertical(state.font)) _fail('Dikey yazım desteklenmiyor');
    final axis = math.sqrt(ref.a * ref.a + ref.b * ref.b);
    final perEm = state.size * axis; // 1000 birimlik kerning'in kullanıcı uzayı karşılığı
    if (perEm.abs() < 1e-9) _fail('Yazı boyutu sıfır');
    double along(NativeTextRef t) => ((t.e - ref.e) * ref.a + (t.f - ref.f) * ref.b) / axis;

    // Eski bitiş: karakter ilerlemesi (kodlarla karakterler birebirse), değilse mürekkep.
    var oldEnd = line.gapEnd ?? double.negativeInfinity;
    if (line.gapEnd == null) {
      for (final r in line.removed) {
        final advance = _advance(r);
        oldEnd = math.max(oldEnd, advance == null ? r.inkEnd : along(patch.texts[r.ordinal]) + advance);
      }
    }

    // Korunan baş ve son
    final total = first.widths.length;
    final head = _slice(show, first, 0, line.head.codes, gapAfter: line.head.gap);
    final tail = _slice(show, first, total - line.tail.codes, total, gapBefore: line.tail.gap, rest: !line.tail.isEmpty);

    // Yeni metin
    final array = StringBuffer();
    var newEnd = head.advance;
    String? font;
    for (final piece in line.pieces) {
      final created = _created[(line.id, piece.part)];
      if (created == null) _fail('Yeni metin bulunamadı');
      font = created.$1;
      final codes = created.$2;
      if (piece.gapBefore != 0) {
        array.write(' ${_num(-piece.gapBefore / perEm * 1000)} ');
        newEnd += piece.gapBefore;
      }
      final composite = line.fallbackFont || _isComposite(state.font);
      final count = composite ? codes.length ~/ 2 : codes.length;
      newEnd += piece.widths.fold(0.0, (s, w) => s + w) + state.charSpace * count * axis;
      // Kelime aralığı (iki yana yaslı metin) 2 baytlık kodlara uygulanmaz: elle verilir.
      final splitSpaces = line.fallbackFont && state.wordSpace != 0 && count == piece.widths.length;
      if (splitSpaces) {
        var from = 0;
        for (final space in piece.spaces) {
          array
            ..write(_hex(codes, from * 2, (space + 1) * 2))
            ..write(' ${_num(-state.wordSpace / state.size * 1000)} ');
          from = space + 1;
        }
        array.write(_hex(codes, from * 2, codes.length));
      } else {
        array.write(_hex(codes, 0, codes.length));
      }
      if (splitSpaces || !composite) newEnd += state.wordSpace * piece.spaces.length * axis;
    }
    newEnd += line.trailingGap;
    final middleEnd = newEnd;
    if (line.trailingGap != 0 && tail.array.isNotEmpty) array.write(' ${_num(-line.trailingGap / perEm * 1000)} ');
    newEnd += tail.advance;

    // Kaldır / yerine yaz
    for (final r in line.removed) {
      final isTarget = identical(r, first) && (line.pieces.isNotEmpty || head.array.isNotEmpty || tail.array.isNotEmpty);
      final content = isTarget
          ? _newText(line, show, ref, font, head.array, '$array', tail.array, headEnd: head.advance / axis, middleEnd: middleEnd / axis)
          : '';
      _replaceShow(r.ordinal, content, restoreLine: isTarget && font != null && line.shear != 0);
      _stripActualText(shows[r.ordinal].marks);
    }

    // Sonrakileri kaydır. Geniş boşluk (tablo sütunu) farkı yutabiliyorsa oradan sonrası yerinde kalır.
    final delta = newEnd - oldEnd;
    if (delta.abs() < 0.01) return;
    final em = state.size.abs() * math.sqrt(ref.c * ref.c + ref.d * ref.d);
    var previousEnd = oldEnd;
    for (final f in line.following) {
      final gap = f.start - previousEnd;
      if (gap > 0.6 * em && delta < gap - 0.3 * em) break;
      _shiftShow(f.ordinal, delta);
      previousEnd = math.max(previousEnd, f.end);
    }
  }

  /// Kaldırılan nesnenin ilerlemesi; kodlar karakterlerle birebir değilse `null`.
  double? _advance(RemovedText r) {
    final s = shows[r.ordinal];
    final ref = patch.texts[r.ordinal];
    final axis = math.sqrt(ref.a * ref.a + ref.b * ref.b);
    var bytes = 0;
    var kerning = 0.0;
    var spaces = 0;
    final composite = _isComposite(s.state.font);
    var started = false;
    for (final part in s.parts) {
      if (part is PdfString) {
        if (part.bytes.isNotEmpty) started = true;
        bytes += part.bytes.length;
        if (!composite) spaces += part.bytes.where((b) => b == 0x20).length;
      } else if (part is double && started) {
        kerning -= part;
      }
    }
    final count = composite ? bytes ~/ 2 : bytes;
    if (r.widths.length != count) return null;
    final natural = r.widths.fold(0.0, (sum, w) => sum + w);
    return natural + (kerning / 1000 * s.state.size + s.state.charSpace * count + s.state.wordSpace * spaces) * axis;
  }

  /// Gösterimin [from, to) kodları: TJ dizisi olarak metni ve ilerlemesi (kullanıcı uzayı).
  /// İçteki kerning korunur; uçlardaki yalnızca istenirse.
  ({String array, double advance}) _slice(
    _Show s,
    RemovedText r,
    int from,
    int to, {
    bool gapBefore = false,
    bool gapAfter = false,
    bool rest = false,
  }) {
    if (from >= to) return (array: '', advance: 0);
    final ref = patch.texts[r.ordinal];
    final axis = math.sqrt(ref.a * ref.a + ref.b * ref.b);
    final composite = _isComposite(s.state.font);
    final unit = composite ? 2 : 1;
    final out = StringBuffer();
    var advance = 0.0;
    var at = 0; // şimdiye dek geçilen kod
    for (final part in s.parts) {
      if (part is PdfString) {
        final count = part.bytes.length ~/ unit;
        final a = math.max(from - at, 0);
        final b = math.min(to - at, count);
        if (a < b) {
          out.write(_hex(part.bytes, a * unit, b * unit));
          for (var i = at + a; i < at + b; i++) {
            advance += r.widths[i] + s.state.charSpace * axis;
          }
          if (!composite) advance += part.bytes.sublist(a, b).where((v) => v == 0x20).length * s.state.wordSpace * axis;
        }
        at += count;
      } else if (part is double && at > 0) {
        final inside = at > from && at < to;
        if (inside || (at == from && gapBefore) || (at == to && (gapAfter || rest))) {
          out.write(' ${_num(part)} ');
          advance -= part / 1000 * s.state.size * axis;
        }
      }
    }
    return (array: '$out', advance: advance);
  }

  /// Nesnenin satır matrisine (Tlm) göre metin uzayındaki başlangıcı (PDFium'un konumundan).
  double? _startX(int ordinal) {
    if (ordinal >= patch.texts.length) return shows[ordinal].knownX;
    final s = shows[ordinal];
    final t = patch.texts[ordinal];
    final inverse = s.state.ctm.inverse();
    if (inverse == null) return null;
    final (px, py) = inverse.apply(t.e, t.f);
    final m = s.lineMatrix;
    final vx = px - s.state.rise * m.c - m.e;
    final vy = py - s.state.rise * m.d - m.f;
    final length = m.a * m.a + m.b * m.b;
    if (length < 1e-18) return null;
    return (vx * m.a + vy * m.b) / length;
  }

  /// Nesneden sonraki metin konumu; yalnızca ondan devam eden bir gösterim varsa bilinir.
  double? _endX(int ordinal) {
    if (ordinal + 1 >= shows.length) return null;
    final next = shows[ordinal + 1];
    final since = next.sincePrevious;
    if (since == null) return null;
    final x = _startX(ordinal + 1);
    return x == null ? _fail('Metin konumu hesaplanamadı') : x - since;
  }

  /// `'` ve `"` operatörlerinin yan etkileri (yeni satır, aralıklar) korunur.
  String _prefix(_Show s) => switch (s.op.name) {
    "'" => 'T* ',
    '"' => '${_num(s.state.wordSpace)} Tw ${_num(s.state.charSpace)} Tc T* ',
    _ => '',
  };

  void _replaceShow(int ordinal, String content, {bool restoreLine = false}) {
    final s = shows[ordinal];
    final out = StringBuffer(_prefix(s));
    if (content.isNotEmpty) {
      // Eğik metin konumunu kendisi kurar; baştaki kerning ikinci kez uygulanmaz.
      if (s.leading != 0 && !restoreLine) out.write('[${_kern(s, s.leading)}] TJ ');
      out.write(content);
    }
    final end = _endX(ordinal);
    if (end != null) {
      // Sonraki metin bunun bittiği yerden devam ediyor: konum açıkça kurulur.
      out.write('${_matText(s.lineMatrix)} Tm ');
      if (end.abs() > 1e-6) out.write('[${_kern(s, end)}] TJ ');
    } else if (restoreLine) {
      out.write('${_matText(s.lineMatrix)} Tm ');
    }
    _edit(s.op.start, s.op.end, '$out');
  }

  void _shiftShow(int ordinal, double delta) {
    final s = shows[ordinal];
    final ref = patch.texts[ordinal];
    final axis = math.sqrt(ref.a * ref.a + ref.b * ref.b);
    final perEm = s.state.size * axis;
    if (perEm.abs() < 1e-9) return;
    final n = delta / perEm * 1000;
    final parts = StringBuffer();
    for (final part in s.parts) {
      if (part is PdfString) parts.write(_hex(part.bytes, 0, part.bytes.length));
      if (part is double) parts.write(' ${_num(part)} ');
    }
    _edit(s.op.start, s.op.end, '${_prefix(s)}[${_num(-n)} $parts ${_num(n)}] TJ ');
  }

  /// [headEnd], [middleEnd]: başın ve yeni metnin bitişi (yatay ölçekli metin uzayı, nesne
  /// başlangıcına göre).
  String _newText(
    TextLinePatch line,
    _Show s,
    NativeTextRef ref,
    String? font,
    String head,
    String middle,
    String tail, {
    required double headEnd,
    required double middleEnd,
  }) {
    if (font == null || !line.fallbackFont) return '[$head$middle$tail] TJ ';
    final state = s.state;
    final out = StringBuffer();
    final skewed = line.shear != 0;
    final start = skewed ? _startX(line.removed.first.ordinal) ?? _fail('Metin konumu hesaplanamadı') : 0.0;
    if (skewed) {
      final m = s.lineMatrix;
      final (e, f) = m.apply(start + headEnd * state.scale, 0);
      if (head.isNotEmpty) {
        if (s.leading != 0) out.write('[${_kern(s, s.leading)}] TJ ');
        out.write('[$head] TJ ');
      }
      out.write('${_matText(_Mat(m.a, m.b, m.c + line.shear * m.a, m.d + line.shear * m.b, e, f))} Tm ');
    } else if (head.isNotEmpty) {
      out.write('[$head] TJ ');
    }
    final bold = line.bold && state.renderMode == 0;
    if (bold) {
      // Yapay kalın: dolguyla aynı renkte ince kontur.
      final det = (state.ctm.a * state.ctm.d - state.ctm.b * state.ctm.c).abs();
      final height = state.size.abs() * math.sqrt(ref.c * ref.c + ref.d * ref.d);
      final width = det > 0 ? 0.03 * height / math.sqrt(det) : 0.0;
      out.write('2 Tr ${_num(width)} w ');
      if (state.dash != '[] 0') out.write('[] 0 d ');
      for (final (args, op) in state.fill) {
        out.write('$args ${op.toUpperCase()} ');
      }
    }
    out.write('${_name(font)} ${_num(state.size)} Tf [$middle] TJ ${_name(state.font!)} ${_num(state.size)} Tf ');
    if (bold) {
      out.write('0 Tr ${_num(state.lineWidth)} w ');
      if (state.dash != '[] 0') out.write('${state.dash} d ');
      for (final (args, op) in state.stroke) {
        out.write('$args $op ');
      }
    }
    if (tail.isNotEmpty) {
      if (skewed) {
        out.write('${_matText(s.lineMatrix)} Tm [${_kern(s, start + middleEnd * state.scale)}] TJ ');
      }
      out.write('[$tail] TJ ');
    }
    return '$out';
  }

  /// Metin uzayında [tx] ilerlemesinin TJ sayısı.
  String _kern(_Show s, double tx) {
    final unit = s.state.size * s.state.scale;
    if (unit.abs() < 1e-12) _fail('Yazı boyutu sıfır');
    return _num(-tx / unit * 1000);
  }

  /// Değişen metni saran /ActualText (ve /Alt, /E) eski metni taşır: arama, kopyalama ve
  /// ekran okuyucular onu kullanır. Anahtarlar kaldırılır, etiket (MCID) kalır.
  void _stripActualText(List<_Mark> marks) {
    const stale = {'ActualText', 'Alt', 'E'};
    for (final mark in marks) {
      final op = mark.op;
      if (op.name != 'BDC' || op.args.length < 2 || _edits.containsKey(op.start)) continue;
      final props = op.args.last;
      final dict = props is PdfDict
          ? props
          : props is PdfName
          ? _resource('Properties', props.value)
          : null;
      if (dict == null || !dict.keys.any(stale.contains)) continue;
      final kept = PdfDict({
        for (final MapEntry(:key, :value) in dict.entries.entries)
          // Akışta dolaylı başvuru yazılamaz.
          if (!stale.contains(key) && value is! PdfRef) key: value,
      });
      final tag = op.args.first;
      final bytes = BytesBuilder();
      PdfSerializer().writeDict(bytes, kept);
      _edit(op.start, op.end, '${_name(tag is PdfName ? tag.value : 'Span')} ${String.fromCharCodes(bytes.takeBytes())} BDC ');
    }
  }

  // ------------------------------------------------------------------ Yazma

  void _edit(int start, int end, String text) {
    if (_edits.containsKey(start)) _fail('Aynı metin iki kez düzenlenemez');
    _edits[start] = (end, text);
  }

  Uint8List _rebuild() {
    final out = BytesBuilder(copy: false);
    var at = 0;
    final starts = _edits.keys.toList()..sort();
    for (final start in starts) {
      final (end, text) = _edits[start]!;
      if (start < at) _fail('Çakışan düzenlemeler');
      out.add(Uint8List.sublistView(data, at, start));
      // Komşu belirteçlere yapışmasın.
      out.add(Uint8List.fromList(' $text\n'.codeUnits));
      at = end;
    }
    out.add(Uint8List.sublistView(data, at));
    return out.takeBytes();
  }

  static String _matText(_Mat m) => [m.a, m.b, m.c, m.d, m.e, m.f].map(_num).join(' ');

  /// Üslü gösterim olmadan, ~9 anlamlı basamak.
  static String _num(double v) {
    if (!v.isFinite || v == 0) return '0';
    final magnitude = (math.log(v.abs()) / math.ln10).floor();
    final digits = (8 - magnitude).clamp(0, 14);
    var s = v.toStringAsFixed(digits);
    if (s.contains('.')) s = s.replaceFirst(RegExp(r'\.?0+$'), '');
    return s.isEmpty || s == '-' || s == '-0' ? '0' : s;
  }

  static String _hex(Uint8List bytes, int start, int end) {
    final out = StringBuffer('<');
    for (var i = start; i < end && i < bytes.length; i++) {
      out.write(bytes[i].toRadixString(16).padLeft(2, '0'));
    }
    out.write('>');
    return '$out';
  }

  static String _name(String name) {
    final out = BytesBuilder();
    out.add(PdfSerializer().serialize(PdfName(name)));
    return String.fromCharCodes(out.takeBytes());
  }
}
