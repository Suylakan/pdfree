import 'package:flutter/foundation.dart';

import '../../../core/pdf/models/page_overlay.dart';
import '../../../core/pdf/models/source_document.dart';
import '../../../core/utils/ids.dart';
import 'page_ref.dart';

/// ★ Düzenleme oturumunun tamamı: kaynak dosyalar + sayfa listesi (+ sayfa içerikleri)
/// + eklenen resimlerin verisi.
///
/// Değişmezdir (immutable): her düzenleme yeni bir [EditSession] döndürür. Bu sayede
/// geri al / yinele, önceki oturum nesnesine dönmek kadar basittir ve listeler
/// yapısal paylaşıldığı için bellek maliyeti düşüktür.
///
/// Aşağıdaki düzenleme metotları saf fonksiyonlardır; birim testleriyle doğrulanır.
@immutable
class EditSession {
  EditSession({
    required Map<String, SourceDocument> sources,
    required List<PageRef> pages,
    required this.primarySourceId,
    required this.viewId,
    Map<String, ImageAsset> images = const {},
    Map<String, String> formValues = const {},
    this.password,
  }) : sources = Map.unmodifiable(sources),
       pages = List.unmodifiable(pages),
       images = Map.unmodifiable(images),
       formValues = Map.unmodifiable(formValues),
       assert(sources.containsKey(primarySourceId));

  /// Tek bir dosyadan, sayfaları orijinal sırasıyla içeren oturum.
  factory EditSession.fromSource(SourceDocument source) => EditSession(
    sources: {source.id: source},
    pages: pagesOf(source),
    primarySourceId: source.id,
    viewId: 'view-${source.id}',
  );

  /// Bir kaynağın tüm sayfaları için yeni referanslar.
  static List<PageRef> pagesOf(SourceDocument source) => [
    for (var i = 0; i < source.pageCount; i++) PageRef(id: newId('p'), sourceId: source.id, sourceIndex: i),
  ];

  /// Kimliğe göre kaynak belgeler (birleştirmede birden fazla olur).
  final Map<String, SourceDocument> sources;

  /// Belgenin şu anki sayfa sırası.
  final List<PageRef> pages;

  /// Kullanıcının açtığı ana dosya (başlık, "Kaydet" hedefi).
  final String primarySourceId;

  /// Ekrandaki birleşik görünüm belgesinin kimliği (oturum boyunca sabit).
  final String viewId;

  /// Eklenen resimlerin verisi (kimlik → veri). Anlık görüntüler arasında paylaşılır.
  final Map<String, ImageAsset> images;

  /// Ana belgenin form alanlarına girilen değerler (alan adı → değer).
  /// Yalnızca kullanıcının değiştirdiği alanlar bulunur.
  final Map<String, String> formValues;

  /// Kaydedilen dosyanın açılış şifresi (AES-256). `null` / boş = şifresiz.
  /// Şifreli bir dosya açıldığında onun şifresiyle başlar; yalnızca bellekte tutulur.
  final String? password;

  bool get isProtected => password != null && password!.isNotEmpty;

  SourceDocument get primary => sources[primarySourceId]!;
  int get pageCount => pages.length;

  /// Kaydedilmiş dosyayla birebir aynı mı? (hiç düzenleme yapılmamış)
  bool get isUnmodified =>
      sources.length == 1 &&
      pages.length == primary.pageCount &&
      Iterable<int>.generate(pages.length).every((i) {
        final p = pages[i];
        return p.sourceId == primarySourceId && p.sourceIndex == i && p.quarterTurns == 0 && p.overlays.isEmpty;
      }) &&
      formValues.isEmpty;

  int indexOfPage(String pageId) => pages.indexWhere((p) => p.id == pageId);

  PageRef? pageById(String pageId) {
    final i = indexOfPage(pageId);
    return i < 0 ? null : pages[i];
  }

  EditSession _with({
    List<PageRef>? pages,
    Map<String, SourceDocument>? sources,
    Map<String, ImageAsset>? images,
    Map<String, String>? formValues,
    String? Function()? password,
  }) => EditSession(
    sources: sources ?? this.sources,
    pages: pages ?? this.pages,
    primarySourceId: primarySourceId,
    viewId: viewId,
    images: images ?? this.images,
    formValues: formValues ?? this.formValues,
    password: password == null ? this.password : password(),
  );

  // ------------------------------------------------------------ Form ve koruma

  /// Form alanına değer yazar. Değer zaten buysa oturum DEĞİŞMEZ.
  EditSession setFormValue(String fieldName, String value) {
    if (formValues[fieldName] == value) return this;
    return _with(formValues: {...formValues, fieldName: value});
  }

  /// Çıktının açılış şifresini değiştirir (`null` / boş = şifreyi kaldır).
  EditSession withPassword(String? newPassword) {
    final normalized = (newPassword?.isEmpty ?? true) ? null : newPassword;
    if (normalized == password) return this;
    return _with(password: () => normalized);
  }

  // ------------------------------------------------------------ Sayfa işlemleri

  /// Seçili sayfaları siler. Belgede en az bir sayfa kalmalıdır; aksi hâlde değişmez.
  EditSession deletePages(Set<String> pageIds) {
    final remaining = pages.where((p) => !pageIds.contains(p.id)).toList();
    if (remaining.isEmpty || remaining.length == pages.length) return this;
    return _with(pages: remaining);
  }

  /// Seçili sayfaları [turns] × 90° (saat yönü; negatifse tersi) döndürür.
  EditSession rotatePages(Set<String> pageIds, int turns) {
    if (turns % 4 == 0 || pageIds.isEmpty) return this;
    return _with(pages: [for (final p in pages) pageIds.contains(p.id) ? p.rotatedBy(turns) : p]);
  }

  /// Seçili sayfaları (kendi aralarındaki sırayı koruyarak) [targetIndex] konumuna taşır.
  ///
  /// [targetIndex], taşıma ÖNCESİ listedeki ekleme noktasıdır (0..pageCount).
  EditSession movePages(Set<String> pageIds, int targetIndex) {
    final moving = pages.where((p) => pageIds.contains(p.id)).toList();
    if (moving.isEmpty) return this;
    final before = pages.take(targetIndex.clamp(0, pages.length)).where((p) => !pageIds.contains(p.id)).length;
    final rest = pages.where((p) => !pageIds.contains(p.id)).toList()..insertAll(before, moving);
    if (listEquals(rest.map((p) => p.id).toList(), pages.map((p) => p.id).toList())) return this;
    return _with(pages: rest);
  }

  /// Başka bir dosyanın sayfalarını [index] konumuna ekler (birleştirme).
  EditSession insertSource(SourceDocument source, {int? index, List<int>? pageIndexes}) {
    final newPages = [
      for (final i in pageIndexes ?? List<int>.generate(source.pageCount, (i) => i))
        PageRef(id: newId('p'), sourceId: source.id, sourceIndex: i),
    ];
    final at = (index ?? pages.length).clamp(0, pages.length);
    return _with(
      sources: {...sources, source.id: source},
      pages: [...pages.take(at), ...newPages, ...pages.skip(at)],
    );
  }

  /// Artık hiçbir sayfada kullanılmayan kaynak kimlikleri (kapatılabilir).
  Set<String> get unusedSourceIds {
    final used = pages.map((p) => p.sourceId).toSet()..add(primarySourceId);
    return sources.keys.toSet().difference(used);
  }

  // ------------------------------------------------------------ İçerik (overlay) işlemleri

  /// İçerik ekler ya da aynı kimlikli içeriği günceller.
  EditSession upsertOverlay(String pageId, PageOverlay overlay) {
    return _mapPage(pageId, (p) {
      final i = p.overlays.indexWhere((o) => o.id == overlay.id);
      final list = [...p.overlays];
      i < 0 ? list.add(overlay) : list[i] = overlay;
      return p.copyWith(overlays: list);
    });
  }

  /// İçeriği siler. Böyle bir içerik yoksa oturum DEĞİŞMEZ (aynı nesne döner),
  /// böylece geçmişe boş bir adım eklenmez ve yinele yığını silinmez.
  EditSession removeOverlay(String pageId, String overlayId) {
    final page = pageById(pageId);
    if (page == null || !page.overlays.any((o) => o.id == overlayId)) return this;
    return _mapPage(pageId, (p) => p.copyWith(overlays: p.overlays.where((o) => o.id != overlayId).toList()));
  }

  EditSession addImage(String assetId, ImageAsset asset) => _with(images: {...images, assetId: asset});

  /// Kaynakları yeniden açılmış karşılıklarıyla değiştirir (aynı dosya, yeni kimlik).
  /// Kaydetme başarısız olduğunda düzenlemeleri kaybetmeden kurtarmak için kullanılır.
  EditSession remapSources(Map<String, SourceDocument> replacements, {required String viewId}) {
    String map(String id) => replacements[id]?.id ?? id;
    return EditSession(
      sources: {for (final s in sources.values) map(s.id): replacements[s.id] ?? s},
      pages: [
        for (final p in pages)
          PageRef(
            id: p.id,
            sourceId: map(p.sourceId),
            sourceIndex: p.sourceIndex,
            quarterTurns: p.quarterTurns,
            overlays: p.overlays,
          ),
      ],
      primarySourceId: map(primarySourceId),
      viewId: viewId,
      images: images,
      formValues: formValues,
      password: password,
    );
  }

  EditSession _mapPage(String pageId, PageRef Function(PageRef) change) {
    final i = indexOfPage(pageId);
    if (i < 0) return this;
    final updated = [...pages];
    updated[i] = change(pages[i]);
    return _with(pages: updated);
  }
}
