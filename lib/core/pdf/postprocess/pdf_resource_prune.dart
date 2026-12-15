import 'dart:typed_data';

import 'pdf_content_scan.dart';
import 'pdf_document.dart';
import 'pdf_filters.dart';
import 'pdf_gc.dart';
import 'pdf_objects.dart';

/// Kaynak sözlüğünden kullanılmayan adları budar (silinen sayfaların resim/font artıkları).
///
/// Birçok üretici (FPDF, TCPDF, mPDF, FPDI) TÜM sayfalara aynı /Resources sözlüğünü verir
/// ya da onu sayfa ağacı düğümüne koyar; o sözlük belgedeki bütün resim ve fontları
/// listeler. Bir sayfa silinince onun resimleri bu ortak sözlük üzerinden hâlâ
/// ulaşılabilir kalır. Burada canlı sayfaların (ve onların kullandığı form / görünüm /
/// desen akışlarının) içerikleri taranır, gerçekten kullanılan adlar toplanır ve
/// YALNIZCA kanıtlanabilir şekilde güvenli olan sözlüklerden kullanılmayanlar silinir.
///
/// Güvenli taraf: içeriği çözülemeyen, Type3 font ya da yumuşak maske grubu kullanan
/// ya da taranmayan bir nesnenin de başvurduğu sözlüğe dokunulmaz.
class ResourcePruner {
  ResourcePruner(this.gc);

  final PdfGarbageCollector gc;

  PdfInputDocument get doc => gc.doc;

  /// Budanabilecek kategoriler. /ProcSet ve /ColorSpace asla: /DefaultRGB, /DefaultGray,
  /// /DefaultCMYK içerikte adıyla geçmeden örtük uygulanır (silinirse renkler kayar,
  /// PDF/A bozulur); renk uzayları zaten küçüktür.
  static const categories = ['XObject', 'Font', 'ExtGState', 'Shading', 'Pattern', 'Properties'];

  /// Çözülmüş içerik akışı için üst sınır (bellek).
  static const _maxContentBytes = 256 * 1024 * 1024;

  final Map<PdfDict, _Res> _res = Map.identity();

  /// İçeriği taranan bağlam nesneleri: sayfalar, kaynağı miras veren sayfa ağacı
  /// düğümleri, formlar, görünüm akışları, döşeme desenleri.
  final Set<int> _contexts = {};
  final Set<String> _analyzedForms = {};

  /// Budanan ad sayısı (test ve bilgi için).
  int removedNames = 0;

  /// Sayfa → etkin kaynak sözlüğü (görünüm akışlarının geri dönüş kaynağı).
  final Map<int, _Res?> _pageRes = {};

  /// Açıklama → bulunduğu canlı sayfa.
  final Map<int, int> _annotPage = {};

  /// Kaynak çözümü belirsiz bir kullanım görüldü: hiçbir şey budanmaz (güvenli taraf).
  bool _abort = false;

  /// Bir şey budandıysa `true` (ulaşılabilirlik yeniden hesaplanmalı).
  bool run() {
    final referrers = _buildReferrers();
    for (final page in gc.livePages) {
      _analyzePage(page);
    }
    for (final annot in gc.liveAnnots) {
      var page = _annotPage[annot];
      if (page == null) {
        // /Annots'ta olmayan canlı açıklama (ör. açılır not): /P'si canlı sayfaysa o.
        final pRef = doc.resolveDict(PdfRef(annot, doc.genOf(annot)))?['P'];
        if (pRef is PdfRef && gc.livePages.contains(pRef.num)) page = pRef.num;
      }
      _analyzeAnnot(annot, page);
    }
    if (_abort) return false;
    return _prune(referrers);
  }

  // ------------------------------------------------------------------ Başvuranlar

  /// Ulaşılabilir nesneler arasında: hedef nesne → ona başvuranlar.
  Map<int, Set<int>> _buildReferrers() {
    final out = <int, Set<int>>{};
    void scan(Object? value, int from) {
      if (value is PdfRef) {
        (out[value.num] ??= {}).add(from);
      } else if (value is List) {
        for (final v in value) {
          scan(v, from);
        }
      } else if (value is PdfDict) {
        for (final v in value.entries.values) {
          scan(v, from);
        }
      }
    }

    for (final num in gc.reachable) {
      final obj = doc.getObject(num);
      scan(obj is PdfStream ? obj.dict : obj, num);
    }
    return out;
  }

  // ------------------------------------------------------------------ Çözümleme

  _Res? _resFor(Object? value, int holder) {
    if (value is PdfRef) {
      final dict = doc.resolveDict(value);
      if (dict == null) return null;
      return _res[dict] ??= _Res(dict, objNum: value.num);
    }
    if (value is PdfDict) return _res[value] ??= _Res(value, holder: holder);
    return null;
  }

  void _analyzePage(int num) {
    final page = doc.resolveDict(PdfRef(num, doc.genOf(num)));
    if (page == null) return;
    _contexts.add(num);
    // Kaynaklar: sayfanın kendisinde ya da bir ata düğümde (miras).
    _Res? res;
    PdfDict? node = page;
    var holder = num;
    for (var depth = 0; node != null && depth < 64; depth++) {
      if (node.containsKey('Resources')) {
        res = _resFor(node['Resources'], holder);
        break;
      }
      final parent = node['Parent'];
      if (parent is! PdfRef) break;
      holder = parent.num;
      _contexts.add(holder);
      node = doc.resolveDict(parent);
    }
    _pageRes[num] = res;
    final annots = doc.resolve(page['Annots']);
    if (annots is List) {
      for (final a in annots) {
        if (a is PdfRef) _annotPage[a.num] ??= num;
      }
    }
    final contents = doc.resolve(page['Contents']);
    final streams = <PdfStream>[
      if (contents is PdfStream) contents,
      if (contents is List)
        for (final c in contents)
          if (doc.resolve(c) case final PdfStream s) s,
    ];
    _scanAndFollow(streams, res, res, 0, pageKnown: true);
  }

  /// Görünüm (/AP) akışları: PDFium bunları sayfanın kaynaklarıyla birlikte kurar; kendi
  /// /Resources'u olmayan ya da bir kategorisi eksik görünüm, sayfanınkini kullanır.
  void _analyzeAnnot(int num, int? page) {
    final annot = doc.resolveDict(PdfRef(num, doc.genOf(num)));
    final ap = doc.resolveDict(annot?['AP']);
    if (ap == null) return;
    final pageKnown = page != null;
    final pageRes = page == null ? null : _pageRes[page];
    void form(PdfRef ref) => _analyzeForm(ref, null, pageRes, 0, pageKnown: pageKnown);
    for (final key in const ['N', 'R', 'D']) {
      final value = ap[key];
      if (value is PdfRef) {
        if (doc.getObject(value.num) is PdfStream) {
          form(value);
        } else {
          // Durum sözlüğü: /Yes, /Off … → akışlar
          final states = doc.resolveDict(value);
          for (final v in states?.entries.values ?? const <Object>[]) {
            if (v is PdfRef) form(v);
          }
        }
      } else if (value is PdfDict) {
        for (final v in value.entries.values) {
          if (v is PdfRef) form(v);
        }
      }
    }
  }

  /// [pageRes]: içinde bulunulan sayfanın kaynakları; [pageKnown] `false` ise sayfa
  /// bilinmiyor (geri dönüş gerekirse budama tamamen iptal edilir).
  void _analyzeForm(PdfRef ref, _Res? parentRes, _Res? pageRes, int depth, {required bool pageKnown}) {
    if (depth > 32) {
      parentRes?.unsafe = true;
      pageRes?.unsafe = true;
      return;
    }
    final stream = doc.getObject(ref.num);
    if (stream is! PdfStream) return;
    final ownResources = stream.dict.containsKey('Resources');
    // Kendi kaynağı olmayan form, onu çağıranın (yoksa sayfanın) kaynaklarını kullanır.
    final fallback = parentRes ?? pageRes;
    final key = ownResources
        ? '${ref.num}@${identityHashCode(pageRes)}'
        : '${ref.num}@${identityHashCode(fallback)}@${identityHashCode(pageRes)}';
    if (!_analyzedForms.add(key)) return;
    _contexts.add(ref.num);
    final res = ownResources ? _resFor(stream.dict['Resources'], ref.num) : fallback;
    _scanAndFollow([stream], res, pageRes, depth, pageKnown: pageKnown);
  }

  void _scanAndFollow(List<PdfStream> streams, _Res? res, _Res? pageRes, int depth, {required bool pageKnown}) {
    final used = ContentUsage();
    try {
      // Belirteçler akışlar arasında bölünebilir: hepsi tek içerik gibi taranır.
      final parts = [for (final s in streams) _decode(s)];
      final total = parts.fold<int>(0, (n, p) => n + p.length + 1);
      final joined = Uint8List(total);
      var at = 0;
      for (final part in parts) {
        joined.setRange(at, at + part.length, part);
        at += part.length;
        joined[at++] = 0x0A;
      }
      scanContentStream(joined, used);
    } catch (_) {
      res?.unsafe = true;
      pageRes?.unsafe = true;
      if (res == null && pageRes == null && !pageKnown) _abort = true;
      return;
    }
    if (used.names.isEmpty) return;
    if (res == null) {
      // Kaynaksız akış ad kullanıyor: sayfa bilinmiyorsa nereden çözüleceği belirsiz.
      if (!pageKnown) _abort = true;
      return;
    }
    // Bir kategorinin alt sözlüğü bu kaynakta hiç yoksa PDFium sayfanınkine bakar:
    // o adlar sayfa kaynaklarında "kullanılmış" sayılır.
    final fallback = ContentUsage();
    for (final category in used.names.keys) {
      if (identical(res, pageRes) || doc.resolveDict(res.dict[category]) != null) {
        res.used.putIfAbsent(category, () => {}).addAll(used.of(category));
      } else {
        for (final name in used.of(category)) {
          fallback.add(category, name);
        }
      }
    }
    _follow(used, res, pageRes, depth, pageKnown: pageKnown);
    if (fallback.names.isEmpty) return;
    if (pageRes == null) {
      if (!pageKnown) _abort = true;
      return;
    }
    for (final category in fallback.names.keys) {
      pageRes.used.putIfAbsent(category, () => {}).addAll(fallback.of(category));
    }
    _follow(fallback, pageRes, pageRes, depth, pageKnown: pageKnown);
  }

  /// Kullanılan formları / desenleri tarar; Type3 fontu ve yumuşak maske grubu güvensizdir.
  void _follow(ContentUsage used, _Res res, _Res? pageRes, int depth, {required bool pageKnown}) {
    PdfDict? sub(String category) => doc.resolveDict(res.dict[category]);

    final xobjects = sub('XObject');
    for (final name in used.of('XObject')) {
      final ref = xobjects?[name];
      if (ref is! PdfRef) continue;
      final xo = doc.getObject(ref.num);
      if (xo is PdfStream && xo.dict.nameOf('Subtype') == 'Form') {
        _analyzeForm(ref, res, pageRes, depth + 1, pageKnown: pageKnown);
      }
    }
    final patterns = sub('Pattern');
    for (final name in used.of('Pattern')) {
      final ref = patterns?[name];
      if (ref is PdfRef && doc.getObject(ref.num) is PdfStream) {
        _analyzeForm(ref, res, pageRes, depth + 1, pageKnown: pageKnown);
      }
    }
    final fonts = sub('Font');
    for (final name in used.of('Font')) {
      final font = doc.resolveDict(fonts?[name]);
      if (font?.nameOf('Subtype') == 'Type3') {
        // Glif yordamları bu sözlükteki adları da kullanabilir: taranmadığı için dokunma.
        res.unsafe = true;
        pageRes?.unsafe = true;
        final own = _resFor(font!['Resources'], -1);
        own?.unsafe = true;
      }
    }
    final states = sub('ExtGState');
    for (final name in used.of('ExtGState')) {
      final gs = doc.resolveDict(states?[name]);
      final smask = doc.resolve(gs?['SMask']);
      if (smask is PdfDict) {
        res.unsafe = true; // grup formu taranmıyor
        pageRes?.unsafe = true;
      }
    }
  }

  Uint8List _decode(PdfStream stream) {
    final filters = filterNames(doc.resolve(stream.dict['Filter']));
    final raw = doc.readRaw(stream);
    if (filters.isEmpty) return raw;
    if (filters.length == 1 && (filters[0] == 'FlateDecode' || filters[0] == 'Fl') && stream.dict['DecodeParms'] == null) {
      return inflateBytesLimited(raw, maxOutput: _maxContentBytes);
    }
    throw const ContentScanException('Desteklenmeyen içerik filtresi');
  }

  // ------------------------------------------------------------------ Budama

  bool _isPrunable(_Res r, Map<int, Set<int>> referrers) {
    if (r.unsafe) return false;
    final num = r.objNum;
    if (num == null) return r.holder != null && _contexts.contains(r.holder);
    // Dolaylı sözlüğe başvuranların HEPSİ taranmış bağlamlar olmalı.
    return (referrers[num] ?? const {}).every(_contexts.contains);
  }

  bool _prune(Map<int, Set<int>> referrers) {
    // Dolaylı alt sözlük (ör. /Font 12 0 R) → onu kullanan (kaynak, kategori) çiftleri.
    final shared = <int, List<(_Res, String)>>{};
    final blocked = <int>{};
    var changed = false;

    for (final r in _res.values) {
      final prunable = _isPrunable(r, referrers);
      for (final category in categories) {
        final value = r.dict[category];
        if (value is PdfRef) {
          if (prunable) {
            (shared[value.num] ??= []).add((r, category));
          } else {
            blocked.add(value.num);
          }
        } else if (value is PdfDict && prunable) {
          changed |= _removeUnused(value, r.used[category] ?? const {});
        }
      }
    }

    shared.forEach((subNum, users) {
      if (blocked.contains(subNum)) return;
      final category = users.first.$2;
      if (users.any((u) => u.$2 != category)) return; // aynı sözlük farklı kategoride: dokunma
      final allowed = {for (final (r, _) in users) r.objNum ?? r.holder};
      if (!(referrers[subNum] ?? const {}).every(allowed.contains)) return;
      final dict = doc.resolveDict(PdfRef(subNum, doc.genOf(subNum)));
      if (dict == null) return;
      final used = {for (final (r, c) in users) ...?r.used[c]};
      changed |= _removeUnused(dict, used);
    });
    return changed;
  }

  bool _removeUnused(PdfDict dict, Set<String> used) {
    final unused = [
      for (final key in dict.keys)
        if (!used.contains(key)) key,
    ];
    for (final key in unused) {
      dict.remove(key);
    }
    removedNames += unused.length;
    return unused.isNotEmpty;
  }
}

/// Bir /Resources sözlüğü ve içeriklerin ondan kullandığı adlar.
class _Res {
  _Res(this.dict, {this.objNum, this.holder});

  final PdfDict dict;

  /// Dolaylı nesneyse numarası.
  final int? objNum;

  /// Doğrudan (satır içi) ise içinde bulunduğu nesne.
  final int? holder;

  final Map<String, Set<String>> used = {};
  bool unsafe = false;
}
