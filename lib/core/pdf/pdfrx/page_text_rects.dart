import 'dart:ui';

import 'package:pdfrx/pdfrx.dart';

import '../models/page_geometry.dart';

/// [text]'in karakter kutuları, döndürülmemiş sayfa uzayında (sol-üst orijin, punto).
///
/// [page], metnin alındığı AYNI sayfa olmalı: PDF koordinatı (sol-alt orijin) onun
/// döndürülmemiş yüksekliğiyle çevrilir.
List<Rect> charRectsInPageSpace(PdfPageText text, PdfPage page) {
  final h = PageGeometry.unrotate(Size(page.width, page.height), page.rotation.index).height;
  return [for (final r in text.charRects) Rect.fromLTRB(r.left, h - r.top, r.right, h - r.bottom)];
}
