import 'package:flutter/foundation.dart';

import '../../../core/pdf/models/page_overlay.dart';

/// Düzenlenen belgedeki tek bir sayfa: hangi kaynağın kaçıncı sayfası, ne kadar
/// döndürülmüş ve üzerine neler eklenmiş.
///
/// Sayfa silme / sıralama / döndürme gerçek PDF'e dokunmaz, yalnızca bu
/// referans listesini değiştirir. PDF ancak kaydederken yeniden üretilir.
/// İşaretlemeler sayfanın içinde tutulduğu için sayfa taşınınca onlar da taşınır.
@immutable
class PageRef {
  const PageRef({
    required this.id,
    required this.sourceId,
    required this.sourceIndex,
    this.quarterTurns = 0,
    this.overlays = const [],
  }) : assert(sourceIndex >= 0),
       assert(quarterTurns >= 0 && quarterTurns < 4);

  /// Kararlı kimlik: sayfa sırası değişse de aynı kalır (seçim, sürükle-bırak için).
  final String id;

  final String sourceId;

  /// Kaynak belgedeki 0 tabanlı sayfa sırası.
  final int sourceIndex;

  /// Orijinal yönelime EKLENEN saat yönü 90° döndürme sayısı (0–3).
  final int quarterTurns;

  /// Bu sayfaya eklenmiş içerikler (çizim sırasına göre).
  final List<PageOverlay> overlays;

  /// Görüntüleyicinin aynı sayfa görüntüsünü yeniden kullanabilmesi için anahtar.
  ({String sourceId, int sourceIndex, int quarterTurns}) get viewKey =>
      (sourceId: sourceId, sourceIndex: sourceIndex, quarterTurns: quarterTurns);

  PageRef rotatedBy(int turns) => copyWith(quarterTurns: (quarterTurns + turns) & 3);

  PageRef copyWith({int? quarterTurns, List<PageOverlay>? overlays}) => PageRef(
    id: id,
    sourceId: sourceId,
    sourceIndex: sourceIndex,
    quarterTurns: quarterTurns ?? this.quarterTurns,
    overlays: overlays ?? this.overlays,
  );

  @override
  String toString() => 'PageRef($id: $sourceId#$sourceIndex, ${quarterTurns * 90}°, ${overlays.length} overlay)';
}
