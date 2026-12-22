import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../models/form_field.dart';
import '../models/page_overlay.dart' show MarkupKind, MarkupLine;
import '../text_lines.dart';

export '../models/page_overlay.dart' show MarkupKind, MarkupLine;

/// Görüntü sıkıştırma seviyesi (kayıpsız temizlik her kayıtta yapılır).
enum CompressionLevel { none, high, balanced, small }

/// Kaydedilecek belgenin tarifi: hangi kaynaktan hangi sayfa, hangi dönüşle ve
/// üzerine hangi içerikler yazılacak.
///
/// Saf veridir; PDFium'un arka plan isolate'ine gönderilir. Tüm koordinatlar
/// döndürülmemiş sayfa uzayında, sol-üst orijinli ve punto cinsindendir.
@immutable
class ExportPlan {
  const ExportPlan({
    required this.pages,
    this.fontBytes,
    this.baseSourceId,
    this.formEdits = const [],
    this.password,
    this.compression = CompressionLevel.none,
  });

  final List<ExportPage> pages;

  /// Metin kutuları için gömülecek Unicode TrueType font (yalnızca metin varsa).
  final Uint8List? fontBytes;

  /// Çıktının üzerine kurulacağı kaynak: yer imleri, form alanları ve belge
  /// bilgileri bu belgeden korunur. `null` = boş yeni belge.
  final String? baseSourceId;

  /// [baseSourceId] belgesinin form alanlarına yazılacak değerler.
  final List<FormFieldEdit> formEdits;

  /// Çıktının açılış şifresi (AES-256). `null` / boş = şifresiz.
  final String? password;

  final CompressionLevel compression;

  bool get hasContent => pages.any((p) => p.ops.isNotEmpty);
}

@immutable
class ExportPage {
  const ExportPage({required this.sourceId, required this.sourceIndex, this.quarterTurns = 0, this.ops = const []})
    : blankSize = null;

  /// Kaynaktan gelmeyen, verilen boyutta boş sayfa (ör. resimden PDF).
  const ExportPage.blank(Size this.blankSize, {this.ops = const []}) : sourceId = '', sourceIndex = 0, quarterTurns = 0;

  final String sourceId;
  final int sourceIndex;
  final int quarterTurns;
  final List<ExportOp> ops;

  /// Boş sayfanın boyutu (punto). `null` = kaynaktan gelen sayfa.
  final Size? blankSize;

  bool get isBlank => blankSize != null;
}

/// Sayfaya yazılacak tek bir içerik.
sealed class ExportOp {
  const ExportOp();
}

/// Vurgulama / altı çizme / üstü çizme açıklaması (PDF annotation, düzenlenebilir).
final class MarkupOp extends ExportOp {
  const MarkupOp({required this.kind, required this.lines, required this.color});

  final MarkupKind kind;
  final List<MarkupLine> lines;
  final int color;
}

/// Mürekkep (serbest çizim) açıklaması.
final class InkOp extends ExportOp {
  const InkOp({required this.strokes, required this.color, required this.width});

  final List<List<Offset>> strokes;
  final int color;
  final double width;
}

/// Yapışkan not açıklaması.
final class NoteOp extends ExportOp {
  const NoteOp({required this.rect, required this.text, required this.color});

  final Rect rect;
  final String text;
  final int color;
}

/// Bir satır metin: [origin] taban çizgisinin başı; [xAxis] metnin ilerleme yönü,
/// [yAxis] metnin "yukarı" yönündeki noktalar (origin'den 1 punto uzakta).
@immutable
class TextLineOp {
  const TextLineOp({required this.text, required this.origin, required this.xAxis, required this.yAxis});

  final String text;
  final Offset origin;
  final Offset xAxis;
  final Offset yAxis;
}

/// Kalıcı sayfa metni (gömülü fontla).
final class TextOp extends ExportOp {
  const TextOp({required this.lines, required this.fontSize, required this.color});

  final List<TextLineOp> lines;
  final double fontSize;
  final int color;
}

/// Kalıcı resim. Konum, birim karenin üç köşesiyle verilir (dönmüş resim için):
/// [origin] = resmin sol-alt köşesi, [xCorner] = sağ-alt, [yCorner] = sol-üst.
final class ImageOp extends ExportOp {
  const ImageOp({
    required this.origin,
    required this.xCorner,
    required this.yCorner,
    required this.bytes,
    required this.isJpeg,
    required this.pixelWidth,
    required this.pixelHeight,
  });

  final Offset origin;
  final Offset xCorner;
  final Offset yCorner;

  /// JPEG ise dosya baytları (aynen gömülür); değilse BGRA ham pikseller.
  final Uint8List bytes;
  final bool isJpeg;
  final int pixelWidth;
  final int pixelHeight;
}

/// Kalıcı vektör çizgiler (imza).
final class PathOp extends ExportOp {
  const PathOp({required this.strokes, required this.color, required this.width});

  final List<List<Offset>> strokes;
  final int color;
  final double width;
}

/// Görünmez (aranabilir / kopyalanabilir) bir metin satırı. [origin] taban çizgisinin
/// başı; [xAxis] / [yAxis] origin'den 1 punto uzaklıkta, satır yönü ve "yukarı" yönü.
/// Yazı, satırın [width] genişliğine yatay olarak sığdırılır.
@immutable
class InvisibleLineOp {
  const InvisibleLineOp({
    required this.text,
    required this.origin,
    required this.xAxis,
    required this.yAxis,
    required this.width,
    required this.height,
  });

  final String text;
  final Offset origin;
  final Offset xAxis;
  final Offset yAxis;
  final double width;
  final double height;
}

/// OCR metin katmanı (görünmez metin, gömülü Unicode fontla).
final class InvisibleTextOp extends ExportOp {
  const InvisibleTextOp({required this.lines});

  final List<InvisibleLineOp> lines;
}

/// Özgün bir metin satırının yeniden yazılması: [objects] (satır sırasıyla, okunduğu
/// hâliyle) bulunur, metinleri [originalText] olmalıdır; satır [newText] olur.
@immutable
class ReplaceLineOp {
  const ReplaceLineOp({required this.objects, required this.originalText, required this.newText});

  final List<PdfTextObject> objects;
  final String originalText;
  final String newText;
}

/// Sayfadaki özgün metin satırlarını düzenler (kaydederken diğer içeriklerden önce).
final class ReplaceTextOp extends ExportOp {
  const ReplaceTextOp({required this.lines});

  final List<ReplaceLineOp> lines;
}
