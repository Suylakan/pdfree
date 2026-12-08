import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'page_image_export.dart';

/// "Sayfaları resim olarak kaydet" seçenekleri.
@immutable
class ExportImagesSettings {
  const ExportImagesSettings({this.allPages = true, this.format = PageImageFormat.png, this.dpi = 150});

  /// `true` = tüm sayfalar, `false` = yalnızca geçerli sayfa.
  final bool allPages;
  final PageImageFormat format;

  /// [kPageImageDpis] değerlerinden biri.
  final int dpi;

  ExportImagesSettings copyWith({bool? allPages, PageImageFormat? format, int? dpi}) => ExportImagesSettings(
    allPages: allPages ?? this.allPages,
    format: format ?? this.format,
    dpi: dpi ?? this.dpi,
  );

  @override
  bool operator ==(Object other) =>
      other is ExportImagesSettings && other.allPages == allPages && other.format == format && other.dpi == dpi;

  @override
  int get hashCode => Object.hash(allPages, format, dpi);

  @override
  String toString() => 'ExportImagesSettings(allPages: $allPages, $format, $dpi dpi)';
}

/// Son seçilen seçenekleri uygulama açık kaldıkça hatırlar (diske yazılmaz).
class ExportImagesSettingsController extends Notifier<ExportImagesSettings> {
  @override
  ExportImagesSettings build() => const ExportImagesSettings();

  void remember(ExportImagesSettings settings) => state = settings;
}

final exportImagesSettingsProvider = NotifierProvider<ExportImagesSettingsController, ExportImagesSettings>(
  ExportImagesSettingsController.new,
);
