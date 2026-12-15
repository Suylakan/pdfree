import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// Resimden PDF'te sayfa boyutu seçeneği.
enum ConvertPageSize {
  a4(Size(595.28, 841.89)),
  letter(Size(612, 792)),

  /// Sayfa resmin en-boy oranını alır (uzun kenar [ConvertPageSize.fitLongSide]).
  fitImage(null);

  const ConvertPageSize(this.portraitSize);

  /// Dikey sayfa boyutu (punto); [fitImage] için `null`.
  final Size? portraitSize;

  /// "Resme uy" sayfasının uzun kenarı (punto, ≈ A4 uzun kenarı).
  static const double fitLongSide = 842;
}

/// Kenar boşluğu seçeneği (punto).
enum ConvertMargin {
  none(0),
  narrow(18),
  normal(36);

  const ConvertMargin(this.points);

  final double points;
}

/// Sayfa düzeni seçenekleri. Varsayılan: A4, kenar boşluğu yok.
@immutable
class ConvertOptions {
  const ConvertOptions({this.pageSize = ConvertPageSize.a4, this.margin = ConvertMargin.none, this.recognizeText = true});

  final ConvertPageSize pageSize;
  final ConvertMargin margin;

  /// Oluşturduktan sonra metin tanınsın mı? (Aranabilir / kopyalanabilir PDF.)
  final bool recognizeText;

  ConvertOptions copyWith({ConvertPageSize? pageSize, ConvertMargin? margin, bool? recognizeText}) => ConvertOptions(
    pageSize: pageSize ?? this.pageSize,
    margin: margin ?? this.margin,
    recognizeText: recognizeText ?? this.recognizeText,
  );

  @override
  bool operator ==(Object other) =>
      other is ConvertOptions && other.pageSize == pageSize && other.margin == margin && other.recognizeText == recognizeText;

  @override
  int get hashCode => Object.hash(pageSize, margin, recognizeText);
}

/// Tek sayfanın düzeni: sayfa boyutu ve resmin sayfadaki kutusu (sol-üst orijinli, punto).
typedef ConvertPageLayout = ({Size pageSize, Rect imageRect});

/// PDF sayfalarının en küçük kenarı (punto): çok ince resimlerde sayfa kaybolmasın.
const double _minPageSide = 72;

/// [imageSize] (ekranda görünen, döndürülmüş hâliyle; yalnızca oranı önemli) resim için
/// sayfa boyutunu ve resmin yerini hesaplar.
///
/// - A4 / Letter: yatay resim için sayfa da yatay olur (kare resim dikey sayfa).
/// - Resme uy: sayfanın uzun kenarı 842 pt; resim kenar boşluğu kutusunu tam doldurur.
/// - Resim her durumda oranı korunarak kenar boşluğu kutusuna sığdırılır ve ortalanır.
ConvertPageLayout layoutImagePage(Size imageSize, ConvertOptions options) {
  final iw = imageSize.width > 0 ? imageSize.width : 1.0;
  final ih = imageSize.height > 0 ? imageSize.height : 1.0;
  final m = options.margin.points;
  final landscape = iw > ih;

  final Size page;
  final portrait = options.pageSize.portraitSize;
  if (portrait != null) {
    page = landscape ? portrait.flipped : portrait;
  } else {
    // Uzun kenar (boşluklar dahil) 842 pt; resim boşluk kutusunu tam doldurur.
    final long = ConvertPageSize.fitLongSide - 2 * m;
    final short = long * math.min(iw, ih) / math.max(iw, ih);
    final w = (landscape ? long : short) + 2 * m;
    final h = (landscape ? short : long) + 2 * m;
    page = Size(math.max(w, _minPageSide), math.max(h, _minPageSide));
  }

  final box = Rect.fromLTWH(m, m, page.width - 2 * m, page.height - 2 * m);
  final scale = math.min(box.width / iw, box.height / ih);
  final image = Rect.fromCenter(center: box.center, width: iw * scale, height: ih * scale);
  return (pageSize: page, imageRect: image);
}

/// [size]'ı saat yönünde [quarterTurns] çeyrek tur döndürülmüş hâliyle verir.
Size rotatedSize(Size size, int quarterTurns) => quarterTurns.isOdd ? size.flipped : size;
