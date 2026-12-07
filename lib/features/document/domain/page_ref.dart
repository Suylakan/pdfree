import 'package:flutter/foundation.dart';

/// Düzenlenen belgedeki tek bir sayfa: hangi kaynağın kaçıncı sayfası, ne kadar döndürülmüş.
///
/// Sayfa silme / sıralama / döndürme gerçek PDF'e dokunmaz, yalnızca bu
/// referans listesini değiştirir. PDF ancak kaydederken yeniden üretilir.
@immutable
class PageRef {
  const PageRef({required this.sourceId, required this.sourceIndex, this.quarterTurns = 0})
    : assert(sourceIndex >= 0),
      assert(quarterTurns >= 0 && quarterTurns < 4);

  final String sourceId;

  /// Kaynak belgedeki 0 tabanlı sayfa sırası.
  final int sourceIndex;

  /// Orijinal yönelime eklenen saat yönünde 90° döndürme sayısı (0–3).
  final int quarterTurns;

  PageRef rotatedClockwise() => PageRef(sourceId: sourceId, sourceIndex: sourceIndex, quarterTurns: (quarterTurns + 1) % 4);

  PageRef rotatedCounterClockwise() =>
      PageRef(sourceId: sourceId, sourceIndex: sourceIndex, quarterTurns: (quarterTurns + 3) % 4);

  @override
  bool operator ==(Object other) =>
      other is PageRef &&
      other.sourceId == sourceId &&
      other.sourceIndex == sourceIndex &&
      other.quarterTurns == quarterTurns;

  @override
  int get hashCode => Object.hash(sourceId, sourceIndex, quarterTurns);

  @override
  String toString() => 'PageRef($sourceId#$sourceIndex, ${quarterTurns * 90}°)';
}
