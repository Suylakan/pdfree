import 'pdf_document.dart';
import 'pdf_objects.dart';
import 'pdf_resource_prune.dart';

/// Bir başvurunun hedefinin durumu.
enum RefState {
  live,

  /// Sayfa ağacında olmayan sayfa ya da hiç olmayan nesne → dizilerde `null`.
  deadPage,
  missing,

  /// Canlı sayfada olmayan açıklama / tüm widget'ları ölü form alanı → dizilerden çıkarılır.
  deadAnnot,
  deadField,

  /// İçeriği yalnızca ölü sayfalarda olan yapı ağacı öğesi → dizilerden çıkarılır.
  deadStruct,
}

/// Yazarken bir başvuruya ne yapılacağı.
enum RefAction { keep, remove, nullify }

/// Açıklama (annotation) alt türleri (ISO 32000-2, 12.5.6).
const _annotSubtypes = {
  'Text', 'Link', 'FreeText', 'Line', 'Square', 'Circle', 'Polygon', 'PolyLine', 'Highlight', //
  'Underline', 'Squiggly', 'StrikeOut', 'Stamp', 'Caret', 'Ink', 'Popup', 'FileAttachment', 'Sound',
  'Movie', 'Widget', 'Screen', 'PrinterMark', 'TrapNet', 'Watermark', '3D', 'Redact', 'Projection',
  'RichMedia',
};

/// Ölü nesne budamalı çöp toplayıcı.
///
/// PDFium sayfa silince sayfanın içerikleri, açıklamaları ve form widget'ları
/// dosyada kalır; katalog yapıları (AcroForm, Outlines, yapı ağacı) hâlâ onları
/// gösterir. Burada canlı sayfalar sayfa ağacından bulunur, ölü sayfa/açıklama/alan
/// başvuruları kesilir ve yalnızca kökten ulaşılabilen nesneler yazılır.
class PdfGarbageCollector {
  PdfGarbageCollector(this.doc);

  final PdfInputDocument doc;

  final Set<int> livePages = {};
  final Set<int> liveAnnots = {};
  final Set<int> deadFields = {};

  /// İçeriği yalnızca silinen sayfalarda olan yapı (etiket) öğeleri.
  final Set<int> deadStruct = {};

  /// Yazılacak (ulaşılabilir ve canlı) nesneler.
  final Set<int> reachable = {};

  /// Başka bir resmin /SMask'ı olan resimler (JPEG'e çevrilmez).
  final Set<int> maskImages = {};

  late final PdfRef rootRef;
  PdfRef? infoRef;

  /// Budanan anahat öğesi sayısı.
  int outlineItemsRemoved = 0;

  Map<String, Object>? _namedDests;

  void run() {
    final root = doc.trailer['Root'];
    if (root is! PdfRef || doc.resolve(root) is! PdfDict) throw const PdfFormatException('Katalog okunamadı');
    rootRef = root;
    final catalog = doc.resolve(root)! as PdfDict;

    _collectPages(catalog);
    _collectAnnots();
    _collectDeadFields(catalog);
    _dropHybridXfa(catalog);
    _pruneStructTree(catalog);
    _pruneOutlines(catalog);

    final info = doc.trailer['Info'];
    if (info is PdfRef && stateOf(info.num) == RefState.live && doc.resolve(info) is PdfDict) infoRef = info;
    _markReachable([rootRef, ?infoRef]);

    // Ortak / miras kaynak sözlüklerinde yalnızca silinen sayfaların kullandığı adlar
    // budanır; ardından ulaşılabilirlik yeniden hesaplanır (artık başvurulmayan resim,
    // font ve formlar düşer).
    final pruner = ResourcePruner(this);
    if (pruner.run()) {
      reachable.clear();
      maskImages.clear();
      _markReachable([rootRef, ?infoRef]);
    }
    resourceNamesRemoved = pruner.removedNames;
  }

  /// Kaynak sözlüklerinden budanan (kullanılmayan) ad sayısı.
  int resourceNamesRemoved = 0;

  // ------------------------------------------------------------------ Durum

  /// Nesne bir açıklama mı? (/Type /Annot ya da /Rect'li bilinen alt tür)
  static bool isAnnotation(PdfDict dict) {
    final type = dict.nameOf('Type');
    if (type == 'Annot') return true;
    if (type != null) return false;
    final subtype = dict.nameOf('Subtype');
    return subtype != null && _annotSubtypes.contains(subtype) && dict.containsKey('Rect');
  }

  RefState stateOf(int num) {
    final obj = doc.getObject(num);
    if (obj == null) return RefState.missing;
    final dict = obj is PdfDict ? obj : (obj is PdfStream ? obj.dict : null);
    if (dict == null) return RefState.live;
    if (dict.nameOf('Type') == 'Page' && !livePages.contains(num)) return RefState.deadPage;
    if (isAnnotation(dict) && !liveAnnots.contains(num)) return RefState.deadAnnot;
    if (deadFields.contains(num)) return RefState.deadField;
    if (deadStruct.contains(num)) return RefState.deadStruct;
    return RefState.live;
  }

  /// Yazma kuralı: dizide ölü açıklama/alan çıkarılır, ölü sayfa/eksik nesne `null` olur;
  /// sözlükte ölü hedefli anahtar silinir (yazıcı [RefAction.keep] dışını siler).
  ///
  /// Yazılmayan bir nesneye başvuru asla kalmaz: ulaşılabilir olmayan her hedef ölüdür.
  RefAction actionFor(PdfRef ref) {
    if (reachable.contains(ref.num)) return RefAction.keep;
    return switch (stateOf(ref.num)) {
      RefState.deadAnnot || RefState.deadField || RefState.deadStruct => RefAction.remove,
      _ => RefAction.nullify,
    };
  }

  // ------------------------------------------------------------------ Sayfalar

  void _collectPages(PdfDict catalog) => livePages.addAll(_pagesOf(doc, catalog));

  /// Sayfa ağacındaki sayfaların nesne numaraları, belge sırasıyla.
  static List<int> pageNumbers(PdfInputDocument doc) {
    final catalog = doc.resolveDict(doc.trailer['Root']);
    return catalog == null ? const [] : _pagesOf(doc, catalog);
  }

  static List<int> _pagesOf(PdfInputDocument doc, PdfDict catalog) {
    final pages = <int>[];
    final visited = <int>{};
    void walk(Object? node, int depth) {
      if (node is! PdfRef || depth > 64 || !visited.add(node.num)) return;
      final dict = doc.resolveDict(node);
      if (dict == null) return;
      final type = dict.nameOf('Type');
      final kids = doc.resolve(dict['Kids']);
      if (type == 'Pages' || (type == null && kids is List)) {
        if (kids is List) {
          for (final kid in kids) {
            walk(kid, depth + 1);
          }
        }
      } else if (type == 'Page' || type == null) {
        pages.add(node.num);
      }
    }

    walk(catalog['Pages'], 0);
    return pages;
  }

  void _collectAnnots() {
    for (final page in livePages) {
      final dict = doc.resolveDict(PdfRef(page, 0));
      final annots = doc.resolve(dict?['Annots']);
      if (annots is! List) continue;
      for (final a in annots) {
        if (a is PdfRef) liveAnnots.add(a.num);
      }
    }
    // Canlı açıklamanın açılır notu (/Popup) /Annots'ta olmasa da canlıdır.
    for (final a in liveAnnots.toList()) {
      final popup = doc.resolveDict(PdfRef(a, 0))?['Popup'];
      if (popup is PdfRef) liveAnnots.add(popup.num);
    }
  }

  // ------------------------------------------------------------------ Form alanları

  void _collectDeadFields(PdfDict catalog) {
    final acro = doc.resolveDict(catalog['AcroForm']);
    final fields = doc.resolve(acro?['Fields']);
    if (fields is! List) return;
    // Her düğümün sonucu bir kez hesaplanır: aynı widget /Fields'ta hem doğrudan hem
    // ebeveyninin altında listelenmiş olsa da ikinci ziyarette "canlı" sanılmaz.
    final memo = <int, bool>{};
    final visiting = <int>{};

    bool isDead(Object? node, int depth, String? inheritedType) {
      if (node is! PdfRef) return false;
      final known = memo[node.num];
      if (known != null) return known;
      // Döngü ya da aşırı derinlik: güvenli taraf (canlı).
      if (depth > 64 || !visiting.add(node.num)) return false;
      try {
        final obj = doc.getObject(node.num);
        final bool result;
        if (obj == null) {
          result = true; // eksik nesne
        } else {
          final dict = obj is PdfDict ? obj : (obj is PdfStream ? obj.dict : null);
          if (dict == null) {
            result = false;
          } else {
            final annotation = isAnnotation(dict);
            if (annotation && !liveAnnots.contains(node.num)) {
              result = true; // ölü widget
            } else {
              final type = dict.nameOf('FT') ?? inheritedType;
              final kids = doc.resolve(dict['Kids']);
              var allDead = false;
              if (kids is List && kids.isNotEmpty) {
                final dead = [for (final kid in kids) isDead(kid, depth + 1, type)];
                allDead = dead.every((d) => d);
                if (!allDead) _alignButtonOptions(dict, kids, dead, type);
              }
              result = allDead && !annotation;
              if (result) deadFields.add(node.num);
            }
          }
        }
        memo[node.num] = result;
        return result;
      } finally {
        visiting.remove(node.num);
      }
    }

    for (final f in fields) {
      isDead(f, 0, null);
    }
  }

  /// Düğme alanının (/FT /Btn) /Opt dizisi çocuklarla sıra sıra eşleşir: ölü çocuklar
  /// çıkarılırken /Opt'taki karşılıkları da çıkarılır (yoksa kalan widget'ların dışa aktarım
  /// değerleri kayar). /Kids ve /Opt burada birlikte yeniden yazılır.
  void _alignButtonOptions(PdfDict dict, List<Object?> kids, List<bool> dead, String? type) {
    if (!dead.contains(true)) return;
    final opt = doc.resolve(dict['Opt']);
    if (type != 'Btn' || opt is! List || opt.length != kids.length) return;
    dict['Kids'] = [
      for (var i = 0; i < kids.length; i++)
        if (!dead[i]) kids[i],
    ];
    dict['Opt'] = [
      for (var i = 0; i < opt.length; i++)
        if (!dead[i]) opt[i],
    ];
  }

  /// Karma (AcroForm + XFA) formda XFA kaldırılır: uygulama yalnızca AcroForm'u düzenler;
  /// XFA'daki eski değerler ve silinen sayfaların alanları dosyada kalmasın, Acrobat da
  /// eski değerleri göstermesin. Saf XFA (alan listesi boş) olduğu gibi bırakılır.
  void _dropHybridXfa(PdfDict catalog) {
    final acro = doc.resolveDict(catalog['AcroForm']);
    if (acro == null || !acro.containsKey('XFA')) return;
    final fields = doc.resolve(acro['Fields']);
    if (fields is! List || fields.isEmpty) return;
    acro.remove('XFA');
    catalog.remove('NeedsRendering');
  }

  // ------------------------------------------------------------------ Yapı ağacı (etiketler)

  /// Etiketli PDF'te silinen sayfaların yapı öğelerini budar.
  ///
  /// İçeriği (MCID'leri, işaretli içerik başvuruları, nesne başvuruları) yalnızca ölü
  /// sayfalarda olan öğe /Alt, /ActualText gibi metinleriyle birlikte atılır. Canlı bir
  /// öğenin ölü sayfadaki içerik başvuruları da çıkarılır; yoksa /Pg kaldırılınca bu
  /// MCID'ler atanın sayfasına (yanlış içeriğe) bağlanırdı. /IDTree ve /ParentTree
  /// çiftleri hizalı kalacak şekilde temizlenir.
  void _pruneStructTree(PdfDict catalog) {
    final root = doc.resolveDict(catalog['StructTreeRoot']);
    if (root == null) return;
    final visiting = <int>{};

    bool pageDead(Object? pg) {
      if (pg is! PdfRef) return false;
      final state = stateOf(pg.num);
      return state == RefState.deadPage || state == RefState.missing;
    }

    /// [kid] canlı mı? [pg]: geçerli (kendi ya da atadan gelen) sayfa.
    late bool Function(Object? kid, Object? pg, int depth) keep;

    /// Öğenin /K listesini süzer; içerik kalmadıysa `false`.
    bool processElement(PdfDict elem, Object? inheritedPg, int depth) {
      final pg = elem['Pg'] ?? inheritedPg;
      final k = elem['K'];
      if (k == null) return true; // içeriksiz öğe: dokunulmaz
      final resolved = doc.resolve(k);
      final kids = resolved is List ? resolved : [k];
      if (kids.isEmpty) return true;
      final kept = [
        for (final kid in kids)
          if (keep(kid, pg, depth + 1)) kid,
      ];
      if (kept.isEmpty) return false;
      if (kept.length != kids.length) elem['K'] = kept.length == 1 && resolved is! List ? kept.single! : kept;
      return true;
    }

    keep = (Object? kid, Object? pg, int depth) {
      if (depth > 256) return true;
      if (kid is int) return !pageDead(pg); // MCID, geçerli sayfada
      if (kid is PdfRef) {
        if (stateOf(kid.num) == RefState.missing) return false;
        final dict = doc.resolveDict(kid);
        if (dict == null) return true;
        if (!visiting.add(kid.num)) return !deadStruct.contains(kid.num);
        try {
          final alive = _structKidAlive(dict, pg, depth, pageDead, processElement);
          if (!alive && _isStructElem(dict)) deadStruct.add(kid.num);
          return alive;
        } finally {
          visiting.remove(kid.num);
        }
      }
      if (kid is PdfDict) return _structKidAlive(kid, pg, depth, pageDead, processElement);
      return true;
    };

    // Kökün /K'sı (sayfa bilgisi yok)
    final rootK = root['K'];
    if (rootK != null) {
      final resolved = doc.resolve(rootK);
      final kids = resolved is List ? resolved : [rootK];
      final kept = [
        for (final kid in kids)
          if (keep(kid, null, 0)) kid,
      ];
      if (kept.length != kids.length) {
        if (kept.isEmpty) {
          root.remove('K');
        } else {
          root['K'] = kept.length == 1 && resolved is! List ? kept.single! : kept;
        }
      }
    }
    if (deadStruct.isEmpty) return;
    _pruneIdTree(root['IDTree']);
    _pruneParentTree(root['ParentTree']);
  }

  static bool _isStructElem(PdfDict dict) {
    final type = dict.nameOf('Type');
    return (type == null || type == 'StructElem') && dict.containsKey('S');
  }

  bool _structKidAlive(
    PdfDict dict,
    Object? pg,
    int depth,
    bool Function(Object?) pageDead,
    bool Function(PdfDict, Object?, int) processElement,
  ) {
    switch (dict.nameOf('Type')) {
      case 'MCR':
        return !pageDead(dict['Pg'] ?? pg);
      case 'OBJR':
        final obj = dict['Obj'];
        if (obj is PdfRef) {
          final state = stateOf(obj.num);
          if (state != RefState.live) return false;
        }
        return !pageDead(dict['Pg'] ?? pg);
    }
    if (_isStructElem(dict)) return processElement(dict, pg, depth);
    return true;
  }

  /// /IDTree ad ağacından ölü öğelerin (anahtar, değer) çiftlerini çıkarır.
  void _pruneIdTree(Object? node, [int depth = 0, Set<int>? seen]) {
    final visited = seen ?? <int>{};
    if (depth > 32 || (node is PdfRef && !visited.add(node.num))) return;
    final dict = doc.resolveDict(node);
    if (dict == null) return;
    final names = doc.resolve(dict['Names']);
    if (names is List) {
      final kept = <Object>[];
      for (var i = 0; i + 1 < names.length; i += 2) {
        final value = names[i + 1];
        if (value is PdfRef && deadStruct.contains(value.num)) continue;
        kept
          ..add(names[i] as Object)
          ..add(value as Object);
      }
      if (kept.length != names.length) dict['Names'] = kept;
    }
    final kids = doc.resolve(dict['Kids']);
    if (kids is List) {
      for (final kid in kids) {
        _pruneIdTree(kid, depth + 1, visited);
      }
    }
  }

  /// /ParentTree sayı ağacında: değeri ölü öğe olan çift çıkarılır; MCID dizilerindeki
  /// ölü öğeler (sıra = MCID olduğundan) `null` yapılır, dizi tamamen ölüyse çift çıkarılır.
  void _pruneParentTree(Object? node, [int depth = 0, Set<int>? seen]) {
    final visited = seen ?? <int>{};
    if (depth > 32 || (node is PdfRef && !visited.add(node.num))) return;
    final dict = doc.resolveDict(node);
    if (dict == null) return;
    bool isDeadElem(Object? v) => v is PdfRef && deadStruct.contains(v.num);
    final nums = doc.resolve(dict['Nums']);
    if (nums is List) {
      final kept = <Object>[];
      var changed = false;
      for (var i = 0; i + 1 < nums.length; i += 2) {
        final key = nums[i];
        final value = nums[i + 1];
        if (isDeadElem(value)) {
          changed = true;
          continue;
        }
        final array = value is PdfRef ? null : doc.resolve(value);
        if (array is List && array.any(isDeadElem)) {
          changed = true;
          if (array.every((e) => e == null || e is PdfNull || isDeadElem(e))) continue;
          kept
            ..add(key as Object)
            ..add([for (final e in array) isDeadElem(e) ? PdfNull.instance : e as Object]);
          continue;
        }
        kept
          ..add(key as Object)
          ..add(value as Object);
      }
      if (changed) dict['Nums'] = kept;
    }
    final kids = doc.resolve(dict['Kids']);
    if (kids is List) {
      for (final kid in kids) {
        _pruneParentTree(kid, depth + 1, visited);
      }
    }
  }

  // ------------------------------------------------------------------ Anahat (yer imleri)

  void _pruneOutlines(PdfDict catalog) {
    final outlines = doc.resolveDict(catalog['Outlines']);
    if (outlines == null) return;
    final visited = <int>{};
    if (catalog['Outlines'] is PdfRef) visited.add((catalog['Outlines']! as PdfRef).num);
    final visible = _pruneChildren(outlines, visited, 0);
    final count = outlines['Count'];
    if (outlines['First'] == null) {
      outlines.remove('Count');
    } else {
      // Kökte işaret kuralı korunur (normalde pozitif).
      outlines['Count'] = count is num && count < 0 ? -visible : visible;
    }
  }

  /// [parent]'ın çocuklarını budar, bağları kurar; görünür alt öğe sayısını döndürür
  /// (parent açıkken görünecek tüm torunlar).
  int _pruneChildren(PdfDict parent, Set<int> visited, int depth) {
    final items = <(PdfRef, PdfDict)>[];
    var next = parent['First'];
    while (next is PdfRef && visited.add(next.num) && items.length < 1000000) {
      final dict = doc.resolveDict(next);
      if (dict == null) break;
      items.add((next, dict));
      next = dict['Next'];
    }
    if (items.isEmpty) {
      parent.remove('First');
      parent.remove('Last');
      return 0;
    }

    final kept = <(PdfRef, PdfDict)>[];
    var visible = 0;
    for (final (ref, item) in items) {
      final originalCount = item['Count'];
      final open = originalCount is num && originalCount > 0;
      final childVisible = depth < 64 ? _pruneChildren(item, visited, depth + 1) : 0;
      final hasChildren = item['First'] != null;
      if (!hasChildren && _targetsDeadPage(item)) {
        outlineItemsRemoved++;
        continue;
      }
      if (hasChildren) {
        if (originalCount != null) item['Count'] = open ? childVisible : -childVisible;
      } else {
        item.remove('Count');
      }
      kept.add((ref, item));
      visible += 1 + (open && hasChildren ? childVisible : 0);
    }

    // Kardeş bağlarını yeniden kur.
    for (var i = 0; i < kept.length; i++) {
      final item = kept[i].$2;
      if (i > 0) {
        item['Prev'] = kept[i - 1].$1;
      } else {
        item.remove('Prev');
      }
      if (i < kept.length - 1) {
        item['Next'] = kept[i + 1].$1;
      } else {
        item.remove('Next');
      }
    }
    if (kept.isEmpty) {
      parent.remove('First');
      parent.remove('Last');
      return 0;
    }
    parent['First'] = kept.first.$1;
    parent['Last'] = kept.last.$1;
    return visible;
  }

  /// Öğenin hedefi (/Dest ya da /A GoTo /D) ölü bir sayfa mı? Çözülemezse `false`.
  bool _targetsDeadPage(PdfDict item) {
    var dest = item['Dest'];
    if (dest == null) {
      final action = doc.resolveDict(item['A']);
      if (action == null || action.nameOf('S') != 'GoTo') return false;
      dest = action['D'];
    }
    return _destIsDead(dest, 0);
  }

  bool _destIsDead(Object? dest, int depth) {
    if (depth > 8) return false;
    final value = doc.resolve(dest);
    if (value is List) {
      if (value.isEmpty) return false;
      final page = value.first;
      if (page is! PdfRef) return false;
      final state = stateOf(page.num);
      return state == RefState.deadPage || state == RefState.missing;
    }
    if (value is PdfDict) return _destIsDead(value['D'], depth + 1);
    if (value is PdfName) {
      final found = _lookupDest(value.value, preferTree: false);
      return found != null && _destIsDead(found, depth + 1);
    }
    if (value is PdfString) {
      final found = _lookupDest(value.latin1, preferTree: true);
      return found != null && _destIsDead(found, depth + 1);
    }
    return false;
  }

  /// İsimli hedef: /Root /Dests sözlüğü ya da /Root /Names /Dests ad ağacı.
  Object? _lookupDest(String name, {required bool preferTree}) {
    final catalog = doc.resolveDict(rootRef);
    Object? fromDict() => doc.resolveDict(catalog?['Dests'])?[name];
    Object? fromTree() => (_namedDests ??= _readNameTree(doc.resolveDict(catalog?['Names'])?['Dests']))[name];
    return preferTree ? (fromTree() ?? fromDict()) : (fromDict() ?? fromTree());
  }

  Map<String, Object> _readNameTree(Object? rootNode) {
    final out = <String, Object>{};
    final visited = <int>{};
    void walk(Object? node, int depth) {
      if (depth > 32) return;
      if (node is PdfRef && !visited.add(node.num)) return;
      final dict = doc.resolveDict(node);
      if (dict == null) return;
      final names = doc.resolve(dict['Names']);
      if (names is List) {
        for (var i = 0; i + 1 < names.length; i += 2) {
          final key = doc.resolve(names[i]);
          if (key is PdfString) {
            out.putIfAbsent(key.latin1, () => names[i + 1]);
          } else if (key is PdfName) {
            out.putIfAbsent(key.value, () => names[i + 1]);
          }
        }
      }
      final kids = doc.resolve(dict['Kids']);
      if (kids is List) {
        for (final kid in kids) {
          walk(kid, depth + 1);
        }
      }
    }

    walk(rootNode, 0);
    return out;
  }

  // ------------------------------------------------------------------ Ulaşılabilirlik

  void _markReachable(List<PdfRef> roots) {
    final queue = <int>[];
    void mark(PdfRef ref) {
      if (reachable.contains(ref.num)) return;
      if (stateOf(ref.num) != RefState.live) return; // ölü nesnelerin içine girilmez
      reachable.add(ref.num);
      queue.add(ref.num);
    }

    void scan(Object value) {
      if (value is PdfRef) {
        mark(value);
      } else if (value is List) {
        for (final v in value) {
          scan(v);
        }
      } else if (value is PdfDict) {
        for (final v in value.entries.values) {
          scan(v);
        }
      }
    }

    for (final r in roots) {
      mark(r);
    }
    while (queue.isNotEmpty) {
      final num = queue.removeLast();
      final obj = doc.getObject(num);
      if (obj is PdfStream) {
        // /Length yazılırken doğrudan değere çevrilir: uzunluk nesnesi gerekmez.
        obj.dict.entries.forEach((key, v) {
          if (key != 'Length') scan(v);
        });
        if (obj.dict.nameOf('Subtype') == 'Image') {
          final smask = obj.dict['SMask'];
          if (smask is PdfRef) maskImages.add(smask.num);
        }
      } else if (obj != null) {
        scan(obj);
      }
    }
  }
}
