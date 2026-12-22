import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../text_lines.dart';

/// Bir sayfaya eklenen içerik (işaretleme, çizim, not, metin, resim, imza).
///
/// KOORDİNATLAR: Tümü sayfanın DÖNDÜRÜLMEMİŞ hâlinde, sol-üst köşe orijinli,
/// PDF punto (1/72 inç) cinsindendir. Böylece sayfa döndürülse de içerik
/// sayfayla birlikte döner; kaydederken doğrudan PDF koordinatına çevrilir.
///
/// Değişmezdir; düzenleme yeni bir nesne üretir (geri al / yinele için).
@immutable
sealed class PageOverlay {
  const PageOverlay({required this.id});

  final String id;

  /// Seçim ve isabet testi için kaplanan alan.
  Rect get bounds;

  /// İçeriği [delta] kadar kaydırılmış kopya.
  PageOverlay translate(Offset delta);
}

enum MarkupKind { highlight, underline, strikeout }

/// İşaretlenen tek satır: kapladığı alan ve okuma yönü.
///
/// [quarterTurns]: metnin, döndürülmemiş sayfada saat yönünde kaç çeyrek dönük yazıldığı
/// (0 soldan sağa, 1 yukarıdan aşağı, 2 baş aşağı, 3 aşağıdan yukarı okunur). Yatay
/// görünsün diye döndürülmüş sayfalardaki tablolar genellikle 1 ya da 3'tür.
@immutable
class MarkupLine {
  const MarkupLine(this.rect, {this.quarterTurns = 0});

  final Rect rect;
  final int quarterTurns;

  /// Metnin KENDİ yönüne göre köşeleri: sol-üst, sağ-üst, sağ-alt, sol-alt.
  List<Offset> get corners {
    final c = [rect.topLeft, rect.topRight, rect.bottomRight, rect.bottomLeft];
    return [for (var i = 0; i < 4; i++) c[(i + quarterTurns) % 4]];
  }

  /// Yazının yüksekliği (okuma yönüne dik).
  double get textHeight => quarterTurns.isOdd ? rect.width : rect.height;

  /// Altı / üstü çizilirken çizgi kalınlığı.
  double get strokeWidth => (textHeight * 0.08).clamp(0.6, 3.0);

  /// Altı (metnin altında) ya da üstü (ortasında) çizilirken çizginin uçları.
  (Offset, Offset) strokeFor(MarkupKind kind) {
    final [topLeft, topRight, bottomRight, bottomLeft] = corners;
    final t = kind == MarkupKind.strikeout ? 0.5 : 1 - strokeWidth / 2 / (textHeight <= 0 ? 1 : textHeight);
    return (Offset.lerp(topLeft, bottomLeft, t)!, Offset.lerp(topRight, bottomRight, t)!);
  }

  MarkupLine shift(Offset delta) => MarkupLine(rect.shift(delta), quarterTurns: quarterTurns);

  @override
  bool operator ==(Object other) => other is MarkupLine && other.rect == rect && other.quarterTurns == quarterTurns;

  @override
  int get hashCode => Object.hash(rect, quarterTurns);

  @override
  String toString() => 'MarkupLine($rect, $quarterTurns)';
}

/// Metin işaretleme: vurgulama / altı çizme / üstü çizme (satır satır).
final class MarkupOverlay extends PageOverlay {
  const MarkupOverlay({required super.id, required this.kind, required this.lines, required this.color});

  final MarkupKind kind;
  final List<MarkupLine> lines;

  /// ARGB renk.
  final int color;

  @override
  Rect get bounds => lines.map((l) => l.rect).reduce((a, b) => a.expandToInclude(b));

  @override
  MarkupOverlay translate(Offset delta) =>
      MarkupOverlay(id: id, kind: kind, lines: [for (final l in lines) l.shift(delta)], color: color);
}

/// Serbest çizim (mürekkep). PDF'e düzenlenebilir "Ink" açıklaması olarak yazılır.
final class InkOverlay extends PageOverlay {
  const InkOverlay({required super.id, required this.strokes, required this.color, required this.width});

  final List<List<Offset>> strokes;
  final int color;

  /// Çizgi kalınlığı (punto).
  final double width;

  @override
  Rect get bounds {
    final points = strokes.expand((s) => s);
    var r = Rect.fromPoints(points.first, points.first);
    for (final p in points) {
      r = r.expandToInclude(Rect.fromPoints(p, p));
    }
    return r.inflate(width / 2);
  }

  @override
  InkOverlay translate(Offset delta) => InkOverlay(
    id: id,
    strokes: [
      for (final s in strokes) [for (final p in s) p + delta],
    ],
    color: color,
    width: width,
  );
}

/// Yapışkan not: sayfada küçük bir simge, tıklanınca metin. PDF "Text" açıklaması.
final class NoteOverlay extends PageOverlay {
  const NoteOverlay({required super.id, required this.anchor, required this.text, required this.color});

  static const double iconSize = 22;

  /// Simgenin sol-üst köşesi.
  final Offset anchor;
  final String text;
  final int color;

  @override
  Rect get bounds => anchor & const Size(iconSize, iconSize);

  @override
  NoteOverlay translate(Offset delta) => NoteOverlay(id: id, anchor: anchor + delta, text: text, color: color);

  NoteOverlay withText(String value) => NoteOverlay(id: id, anchor: anchor, text: value, color: color);
}

/// Dikdörtgen içine yerleşen içerik (metin kutusu, resim, imza) için ortak taban.
///
/// [quarterTurns]: içerik eklendiği anda sayfanın toplam dönüşü. İçerik o anki
/// görünümde dik görünsün diye kaydedilir; sayfa sonradan döndürülürse
/// içerik de sayfayla birlikte döner.
sealed class BoxOverlay extends PageOverlay {
  const BoxOverlay({required super.id, required this.rect, this.quarterTurns = 0});

  final Rect rect;
  final int quarterTurns;

  @override
  Rect get bounds => rect;

  BoxOverlay withRect(Rect value);

  @override
  BoxOverlay translate(Offset delta) => withRect(rect.shift(delta));
}

/// Sayfaya yazılan metin. PDF'e kalıcı sayfa içeriği olarak (gömülü fontla) yazılır.
final class TextBoxOverlay extends BoxOverlay {
  const TextBoxOverlay({
    required super.id,
    required super.rect,
    super.quarterTurns,
    required this.text,
    required this.fontSize,
    required this.color,
  });

  final String text;
  final double fontSize;
  final int color;

  @override
  TextBoxOverlay withRect(Rect value) =>
      TextBoxOverlay(id: id, rect: value, quarterTurns: quarterTurns, text: text, fontSize: fontSize, color: color);

  TextBoxOverlay copyWith({String? text, double? fontSize, int? color}) => TextBoxOverlay(
    id: id,
    rect: rect,
    quarterTurns: quarterTurns,
    text: text ?? this.text,
    fontSize: fontSize ?? this.fontSize,
    color: color ?? this.color,
  );
}

/// Sayfaya yerleştirilen resim. Bayt verisi oturumdaki [ImageAsset] deposunda tutulur.
final class ImageOverlay extends BoxOverlay {
  const ImageOverlay({required super.id, required super.rect, super.quarterTurns, required this.assetId});

  final String assetId;

  @override
  ImageOverlay withRect(Rect value) => ImageOverlay(id: id, rect: value, quarterTurns: quarterTurns, assetId: assetId);
}

/// İmza: vektör çizgiler. Noktalar kutuya göre 0..1 aralığında normalize edilmiştir;
/// böylece kutu büyütülünce imza netliğini kaybetmez. PDF'e vektör olarak, kalıcı yazılır.
final class SignatureOverlay extends BoxOverlay {
  const SignatureOverlay({
    required super.id,
    required super.rect,
    super.quarterTurns,
    required this.strokes,
    required this.color,
    required this.strokeWidthRatio,
  });

  final List<List<Offset>> strokes;
  final int color;

  /// Çizgi kalınlığı / kutu yüksekliği.
  final double strokeWidthRatio;

  @override
  SignatureOverlay withRect(Rect value) => SignatureOverlay(
    id: id,
    rect: value,
    quarterTurns: quarterTurns,
    strokes: strokes,
    color: color,
    strokeWidthRatio: strokeWidthRatio,
  );
}

/// Resim verisi. Dik duran JPEG fotoğraflar aynen gömülür (yeniden sıkıştırma yok);
/// EXIF ile döndürülmüş JPEG'ler ve diğer biçimler dik PNG'ye çevrilip ham piksel
/// olarak gömülür (PDF görüntüleyiciler EXIF yönünü yok sayar).
@immutable
class ImageAsset {
  const ImageAsset({required this.bytes, required this.isJpeg, required this.pixelWidth, required this.pixelHeight});

  final Uint8List bytes;
  final bool isJpeg;
  final int pixelWidth;
  final int pixelHeight;

  double get aspectRatio => pixelWidth / pixelHeight;
}

/// OCR ile tanınan bir satır: metin ve sayfadaki dörtgeni (sol-üst, sağ-üst, sağ-alt,
/// sol-alt; döndürülmemiş sayfa uzayı, punto).
@immutable
class OcrTextLine {
  const OcrTextLine(this.text, this.quad);

  final String text;
  final List<Offset> quad;
}

/// OCR katmanı (sayfa başına bir tane): ekranda ÇİZİLMEZ, seçilemez. Kaydedilince PDF'e
/// görünmez metin olarak yazılır; taranmış sayfa aranabilir ve kopyalanabilir olur.
final class OcrTextOverlay extends PageOverlay {
  const OcrTextOverlay({required super.id, required this.lines});

  final List<OcrTextLine> lines;

  @override
  Rect get bounds => Rect.zero;

  @override
  OcrTextOverlay translate(Offset delta) => this;
}

/// Sayfadaki özgün bir metin satırının düzenlenmiş hâli. Kaydedince satırın değişen
/// metin nesneleri kaldırılır, yeni metin aynı konum, boyut ve renkle yazılır.
///
/// Ekranda (kaydetmeden önce) özgün satır [coverColor] ile örtülüp yeni metin çizilir.
final class TextEditOverlay extends PageOverlay {
  const TextEditOverlay({required super.id, required this.line, required this.text, this.coverColor = 0xFFFFFFFF});

  /// Özgün satır (okunduğu hâliyle).
  final PdfTextLine line;

  /// Satırın yeni metni.
  final String text;

  /// Önizlemede özgün satırı örten zemin rengi (sayfadan örneklenir).
  final int coverColor;

  @override
  Rect get bounds => line.bounds;

  /// Özgün metin yerinde düzenlenir; taşınamaz.
  @override
  TextEditOverlay translate(Offset delta) => this;

  TextEditOverlay withCover(int color) => TextEditOverlay(id: id, line: line, text: text, coverColor: color);
}
