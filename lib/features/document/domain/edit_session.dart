import 'package:flutter/foundation.dart';

import '../../../core/pdf/models/source_document.dart';
import 'page_ref.dart';

/// ★ Düzenleme oturumunun tamamı: kaynak dosyalar + sayfa listesi.
///
/// Değişmezdir (immutable): her düzenleme yeni bir [EditSession] üretir. Bu
/// sayede geri al / yinele, önceki oturum nesnesine dönmek kadar basittir.
/// (Sonraki özelliklerde sayfa başına işaretleme katmanları da buraya eklenecek.)
@immutable
class EditSession {
  EditSession({required Map<String, SourceDocument> sources, required List<PageRef> pages, required this.primarySourceId})
    : sources = Map.unmodifiable(sources),
      pages = List.unmodifiable(pages),
      assert(sources.containsKey(primarySourceId));

  /// Tek bir dosyadan, sayfaları orijinal sırasıyla içeren oturum.
  factory EditSession.fromSource(SourceDocument source) => EditSession(
    sources: {source.id: source},
    pages: [for (var i = 0; i < source.pageCount; i++) PageRef(sourceId: source.id, sourceIndex: i)],
    primarySourceId: source.id,
  );

  /// Kimliğe göre kaynak belgeler (birleştirmede birden fazla olur).
  final Map<String, SourceDocument> sources;

  /// Belgenin şu anki sayfa sırası.
  final List<PageRef> pages;

  /// Kullanıcının açtığı ana dosya (başlık, "Kaydet" hedefi).
  final String primarySourceId;

  SourceDocument get primary => sources[primarySourceId]!;
  int get pageCount => pages.length;

  /// Sayfalar orijinal dosyayla birebir aynı mı? (hiç düzenleme yapılmamış)
  bool get isUnmodified =>
      sources.length == 1 &&
      pages.length == primary.pageCount &&
      Iterable<int>.generate(pages.length).every(
        (i) => pages[i].sourceId == primarySourceId && pages[i].sourceIndex == i && pages[i].quarterTurns == 0,
      );
}
