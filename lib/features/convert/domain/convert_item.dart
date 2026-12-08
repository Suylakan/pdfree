import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../scan/application/scan_models.dart';
import 'convert_layout.dart';

/// "Resimlerden PDF" listesindeki tek sayfa.
///
/// Bellekte yalnızca yol, düzenleme bilgisi ve (düzenlenmişse) küçük önizleme tutulur;
/// tam çözünürlüklü resim yalnızca gerektiğinde diskten okunur.
@immutable
class ConvertItem {
  const ConvertItem({
    required this.id,
    required this.path,
    required this.width,
    required this.height,
    this.fromCamera = false,
    this.ownsFile = false,
    this.quad = ScanQuad.full,
    this.filter = ScanFilter.original,
    this.quarterTurns = 0,
    this.preview,
    this.revision = 0,
  });

  final String id;

  /// Orijinal resim dosyası (JPEG/PNG…).
  final String path;

  /// Orijinal resmin dik (EXIF yönü uygulanmış) piksel boyutu.
  final int width;
  final int height;

  /// Kamerayla mı çekildi? (Belge adı "Taranan belge" olur.)
  final bool fromCamera;

  /// Dosya bu ekran için oluşturulmuş geçici bir kopya mı? (Kaldırılınca silinir.)
  final bool ownsFile;

  /// Kırpma dörtgeni (dik görüntünün normalize koordinatlarında).
  final ScanQuad quad;
  final ScanFilter filter;

  /// Saat yönünde çeyrek tur (0..3). Kırpma/filtreden SONRA, PDF'e yerleştirirken uygulanır.
  final int quarterTurns;

  /// Düzenlenmiş sayfanın küçük önizlemesi (döndürülmemiş, ~900 px JPEG).
  final ProcessedScan? preview;

  /// Kırpma/filtre her değiştiğinde artar (arka planda hazırlanan çıktıyla eşleştirmek için).
  final int revision;

  /// Kırpıldı ya da filtre uygulandı mı? (Döndürme sayılmaz: kayıpsız uygulanır.)
  bool get isEdited => quad != ScanQuad.full || filter != ScanFilter.original;

  /// Döndürmeden önceki içerik boyutu (yalnızca oranı önemli).
  Size get contentSize {
    final p = preview;
    if (isEdited && p != null) return Size(p.width.toDouble(), p.height.toDouble());
    return Size(width.toDouble(), height.toDouble());
  }

  /// Sayfada görünen (döndürülmüş) boyut.
  Size get displaySize => rotatedSize(contentSize, quarterTurns);

  ConvertItem copyWith({
    ScanQuad? quad,
    ScanFilter? filter,
    int? quarterTurns,
    ProcessedScan? preview,
    bool clearPreview = false,
    int? revision,
  }) {
    return ConvertItem(
      id: id,
      path: path,
      width: width,
      height: height,
      fromCamera: fromCamera,
      ownsFile: ownsFile,
      quad: quad ?? this.quad,
      filter: filter ?? this.filter,
      quarterTurns: quarterTurns ?? this.quarterTurns,
      preview: clearPreview ? null : (preview ?? this.preview),
      revision: revision ?? this.revision,
    );
  }
}

/// Ekranın durumu: sıralı sayfalar ve düzen seçenekleri.
///
/// Saf veridir; tüm liste işlemleri yeni bir durum döndürür (test edilebilir).
@immutable
class ConvertState {
  const ConvertState({this.items = const [], this.options = const ConvertOptions()});

  final List<ConvertItem> items;
  final ConvertOptions options;

  bool get isEmpty => items.isEmpty;

  /// Kamerayla çekilmiş sayfa var mı? (Belge adı için.)
  bool get hasCameraPages => items.any((i) => i.fromCamera);

  int indexOf(String id) => items.indexWhere((i) => i.id == id);

  ConvertItem? itemById(String id) {
    final i = indexOf(id);
    return i < 0 ? null : items[i];
  }

  ConvertState copyWith({List<ConvertItem>? items, ConvertOptions? options}) =>
      ConvertState(items: items ?? this.items, options: options ?? this.options);

  /// Sayfaları sona (ya da [at] konumuna) ekler.
  ConvertState added(Iterable<ConvertItem> added, {int? at}) {
    final list = [...items];
    list.insertAll((at ?? list.length).clamp(0, list.length), added);
    return copyWith(items: List.unmodifiable(list));
  }

  ConvertState removed(String id) =>
      copyWith(items: List.unmodifiable(items.where((i) => i.id != id)));

  /// Sayfayı saat yönünde [turns] çeyrek tur döndürür (negatif = saat yönünün tersi).
  ConvertState rotated(String id, [int turns = 1]) => _update(id, (i) => i.copyWith(quarterTurns: (i.quarterTurns + turns) & 3));

  /// [from] konumundaki sayfayı, sonuç listesinde [to] konumunda olacak şekilde taşır.
  ConvertState moved(int from, int to) {
    if (from < 0 || from >= items.length) return this;
    final list = [...items];
    final item = list.removeAt(from);
    list.insert(to.clamp(0, list.length), item);
    return copyWith(items: List.unmodifiable(list));
  }

  /// Aynı kimlikli sayfayı [item] ile değiştirir (yoksa durum aynı kalır).
  ConvertState replaced(ConvertItem item) => _update(item.id, (_) => item);

  ConvertState _update(String id, ConvertItem Function(ConvertItem) change) {
    final i = indexOf(id);
    if (i < 0) return this;
    final list = [...items];
    list[i] = change(list[i]);
    return copyWith(items: List.unmodifiable(list));
  }
}
