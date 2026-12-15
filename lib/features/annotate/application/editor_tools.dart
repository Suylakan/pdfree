import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Düzenleyicide etkin araç.
///
/// [select]: varsayılan. Sayfayı kaydırma/yakınlaştırma ve eklenen içerikleri
/// seçip taşıma. Diğerleri sayfaya içerik ekler.
enum EditorTool {
  select,
  highlight,
  underline,
  strikeout,
  ink,
  note,
  text,

  /// Sayfadaki özgün metni satır satır düzenler.
  editText;

  /// Sayfa üzerinde sürükleme hareketini araç mı kullanır (görüntüleyici kaydırması kapanır)?
  bool get capturesDrag => this == highlight || this == underline || this == strikeout || this == ink;

  /// Sayfaya dokununca içerik ekleyen araçlar.
  bool get placesOnTap => this == note || this == text;

  bool get isMarkup => this == highlight || this == underline || this == strikeout;
}

/// Araç ayarları (renk, kalınlık, yazı boyutu). Oturumlar arası hatırlanmaz; makul varsayılanlar.
@immutable
class ToolSettings {
  const ToolSettings({
    this.highlightColor = 0xFFFFEB3B,
    this.underlineColor = 0xFF1E88E5,
    this.strikeoutColor = 0xFFE53935,
    this.inkColor = 0xFF1A237E,
    this.inkWidth = 2,
    this.noteColor = 0xFFFFC107,
    this.textColor = 0xFF111111,
    this.fontSize = 14,
  });

  final int highlightColor;
  final int underlineColor;
  final int strikeoutColor;
  final int inkColor;
  final double inkWidth;
  final int noteColor;
  final int textColor;
  final double fontSize;

  /// Araç seçenekleri panelinde gösterilecek renk paleti.
  static const palette = <int>[
    0xFF111111, // siyah
    0xFF1A237E, // lacivert (mürekkep)
    0xFF1E88E5, // mavi
    0xFF43A047, // yeşil
    0xFFE53935, // kırmızı
    0xFFFB8C00, // turuncu
    0xFFFFEB3B, // sarı (vurgulama)
    0xFFEC407A, // pembe
  ];

  static const inkWidths = <double>[1, 2, 4, 8];
  static const fontSizes = <double>[10, 12, 14, 18, 24, 32];

  int colorFor(EditorTool tool) => switch (tool) {
    EditorTool.highlight => highlightColor,
    EditorTool.underline => underlineColor,
    EditorTool.strikeout => strikeoutColor,
    EditorTool.ink => inkColor,
    EditorTool.note => noteColor,
    EditorTool.text || EditorTool.select || EditorTool.editText => textColor,
  };

  ToolSettings withColor(EditorTool tool, int color) => switch (tool) {
    EditorTool.highlight => _copy(highlightColor: color),
    EditorTool.underline => _copy(underlineColor: color),
    EditorTool.strikeout => _copy(strikeoutColor: color),
    EditorTool.ink => _copy(inkColor: color),
    EditorTool.note => _copy(noteColor: color),
    EditorTool.text || EditorTool.select || EditorTool.editText => _copy(textColor: color),
  };

  ToolSettings withInkWidth(double width) => _copy(inkWidth: width);

  ToolSettings withFontSize(double size) => _copy(fontSize: size);

  ToolSettings _copy({
    int? highlightColor,
    int? underlineColor,
    int? strikeoutColor,
    int? inkColor,
    double? inkWidth,
    int? noteColor,
    int? textColor,
    double? fontSize,
  }) => ToolSettings(
    highlightColor: highlightColor ?? this.highlightColor,
    underlineColor: underlineColor ?? this.underlineColor,
    strikeoutColor: strikeoutColor ?? this.strikeoutColor,
    inkColor: inkColor ?? this.inkColor,
    inkWidth: inkWidth ?? this.inkWidth,
    noteColor: noteColor ?? this.noteColor,
    textColor: textColor ?? this.textColor,
    fontSize: fontSize ?? this.fontSize,
  );
}

class EditorToolController extends Notifier<EditorTool> {
  @override
  EditorTool build() => EditorTool.select;

  void select(EditorTool tool) => state = tool;

  /// Aynı araca tekrar basınca "seç" moduna dön.
  void toggle(EditorTool tool) => state = state == tool ? EditorTool.select : tool;
}

final editorToolProvider = NotifierProvider<EditorToolController, EditorTool>(EditorToolController.new);

class ToolSettingsController extends Notifier<ToolSettings> {
  @override
  ToolSettings build() => const ToolSettings();

  void update(ToolSettings Function(ToolSettings) change) => state = change(state);
}

final toolSettingsProvider = NotifierProvider<ToolSettingsController, ToolSettings>(ToolSettingsController.new);

/// Seçili içerik (sayfa + içerik kimliği).
typedef OverlaySelection = ({String pageId, String overlayId});

class OverlaySelectionController extends Notifier<OverlaySelection?> {
  @override
  OverlaySelection? build() => null;

  void select(String pageId, String overlayId) => state = (pageId: pageId, overlayId: overlayId);

  void clear() => state = null;
}

final overlaySelectionProvider = NotifierProvider<OverlaySelectionController, OverlaySelection?>(
  OverlaySelectionController.new,
);
