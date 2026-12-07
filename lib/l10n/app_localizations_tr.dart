// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Turkish (`tr`).
class AppLocalizationsTr extends AppLocalizations {
  AppLocalizationsTr([String locale = 'tr']) : super(locale);

  @override
  String get appTitle => 'PDFree';

  @override
  String get homeTagline => 'Ücretsiz. Filigransız. Tamamen cihazınızda.';

  @override
  String get homeOpenPdf => 'PDF Aç';

  @override
  String get homeDropHint => 'veya PDF dosyasını buraya sürükleyin';

  @override
  String get homeRecentFiles => 'Son açılanlar';

  @override
  String get homeNoRecentFiles => 'Henüz açılmış bir dosya yok';

  @override
  String get homeClearRecent => 'Listeyi temizle';

  @override
  String get homeRemoveRecent => 'Listeden kaldır';

  @override
  String get homeFileMissing =>
      'Dosya bulunamadı. Taşınmış ya da silinmiş olabilir.';

  @override
  String get openingDocument => 'Belge açılıyor…';

  @override
  String get errorOpenFailed => 'Dosya açılamadı';

  @override
  String get errorNotPdf => 'Bu dosya geçerli bir PDF değil';

  @override
  String get errorDropNotPdf => 'Yalnızca PDF dosyaları açılabilir';

  @override
  String get passwordTitle => 'Şifreli belge';

  @override
  String passwordMessage(String fileName) {
    return '$fileName dosyası şifreli. Açmak için şifreyi girin.';
  }

  @override
  String get passwordLabel => 'Şifre';

  @override
  String get passwordWrong => 'Şifre yanlış. Tekrar deneyin.';

  @override
  String get passwordShow => 'Şifreyi göster';

  @override
  String get passwordHide => 'Şifreyi gizle';

  @override
  String get actionOpen => 'Aç';

  @override
  String get actionCancel => 'İptal';

  @override
  String get actionClose => 'Kapat';

  @override
  String get viewerZoomIn => 'Yakınlaştır';

  @override
  String get viewerZoomOut => 'Uzaklaştır';

  @override
  String get viewerFitPage => 'Sayfaya sığdır';

  @override
  String get viewerPages => 'Sayfalar';

  @override
  String viewerPageIndicator(int current, int total) {
    return '$current / $total';
  }

  @override
  String get viewerGoToPage => 'Sayfaya git';

  @override
  String get viewerCloseDocument => 'Belgeyi kapat';

  @override
  String get viewerDocumentInfo => 'Belge bilgisi';

  @override
  String get viewerShowThumbnails => 'Küçük resimleri göster';

  @override
  String get viewerHideThumbnails => 'Küçük resimleri gizle';

  @override
  String get infoFileName => 'Dosya adı';

  @override
  String get infoLocation => 'Konum';

  @override
  String get infoPageCount => 'Sayfa sayısı';

  @override
  String get infoFileSize => 'Boyut';

  @override
  String get infoEncrypted => 'Şifreli';

  @override
  String get yes => 'Evet';

  @override
  String get no => 'Hayır';

  @override
  String pageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sayfa',
      one: '1 sayfa',
    );
    return '$_temp0';
  }

  @override
  String get settingsTheme => 'Tema';

  @override
  String get themeSystem => 'Sistem';

  @override
  String get themeLight => 'Açık';

  @override
  String get themeDark => 'Koyu';

  @override
  String get aboutLicenses => 'Lisanslar';
}
