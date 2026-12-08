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

  @override
  String get actionSave => 'Kaydet';

  @override
  String get actionSaveAs => 'Farklı kaydet';

  @override
  String get actionSaveCopy => 'Kopya olarak kaydet';

  @override
  String get actionOverwrite => 'Üzerine yaz';

  @override
  String get actionDontSave => 'Kaydetme';

  @override
  String get actionDelete => 'Sil';

  @override
  String get actionDone => 'Bitti';

  @override
  String get actionUndo => 'Geri al';

  @override
  String get actionRedo => 'Yinele';

  @override
  String get actionEdit => 'Düzenle';

  @override
  String get actionAdd => 'Ekle';

  @override
  String get unsavedMark => 'Kaydedilmemiş değişiklikler var';

  @override
  String get saveOverwriteTitle => 'Orijinal dosyanın üzerine yazılsın mı?';

  @override
  String saveOverwriteMessage(String fileName) {
    return '$fileName dosyası değiştirilecek. Bu işlem geri alınamaz.';
  }

  @override
  String get saveEncryptedWarning =>
      'Not: Bu belge şifreliydi. Kaydedilen dosya şifresiz olacak.';

  @override
  String get unsavedTitle => 'Değişiklikler kaydedilsin mi?';

  @override
  String unsavedMessage(String fileName) {
    return '$fileName dosyasında kaydedilmemiş değişiklikler var.';
  }

  @override
  String get savingDocument => 'Kaydediliyor…';

  @override
  String get savedMessage => 'Kaydedildi';

  @override
  String get saveFailed => 'Kaydedilemedi';

  @override
  String get saveFailedLocked =>
      'Kaydedilemedi: dosya başka bir uygulamada açık olabilir. Kopya olarak kaydetmeyi deneyin.';

  @override
  String get saveCannotOverwriteOpen =>
      'Açık bir kaynak dosyanın üzerine bu yolla yazılamaz.';

  @override
  String saveRecovered(String path) {
    return 'Kaydedilemedi. Düzenlemeleriniz şu dosyada korundu: $path';
  }

  @override
  String exportedMessage(String fileName) {
    return '$fileName oluşturuldu';
  }

  @override
  String get pagesOrganize => 'Sayfaları düzenle';

  @override
  String get pagesSelectAll => 'Tümünü seç';

  @override
  String get pagesClearSelection => 'Seçimi kaldır';

  @override
  String get pagesRotateLeft => 'Sola döndür';

  @override
  String get pagesRotateRight => 'Sağa döndür';

  @override
  String get pagesDelete => 'Sayfaları sil';

  @override
  String get pagesExtract => 'Ayrı PDF olarak kaydet';

  @override
  String get pagesInsertPdf => 'PDF ekle (birleştir)';

  @override
  String pagesSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sayfa seçili',
      one: '1 sayfa seçili',
    );
    return '$_temp0';
  }

  @override
  String get pagesCannotDeleteAll => 'Belgede en az bir sayfa kalmalı';

  @override
  String get pagesDragHint => 'Sıralamak için sayfaları sürükleyin';

  @override
  String get mergingDocument => 'Belge ekleniyor…';

  @override
  String get toolSelect => 'Seç ve taşı';

  @override
  String get toolHighlight => 'Vurgula';

  @override
  String get toolUnderline => 'Altını çiz';

  @override
  String get toolStrikeout => 'Üstünü çiz';

  @override
  String get toolInk => 'Kalem';

  @override
  String get toolNote => 'Not';

  @override
  String get toolText => 'Metin';

  @override
  String get toolImage => 'Resim';

  @override
  String get toolSignature => 'İmza';

  @override
  String get toolAnnotate => 'İşaretle';

  @override
  String get toolColor => 'Renk';

  @override
  String get toolThickness => 'Kalınlık';

  @override
  String get toolFontSize => 'Yazı boyutu';

  @override
  String get toolOptions => 'Araç seçenekleri';

  @override
  String get toolHintInk => 'Çizmek için sürükleyin';

  @override
  String get toolHintMarkup => 'Metnin üzerinden sürükleyin';

  @override
  String get toolHintTap => 'Eklemek için sayfaya dokunun';

  @override
  String get noteTitle => 'Not';

  @override
  String get noteHint => 'Notunuzu yazın';

  @override
  String get textTitle => 'Metin';

  @override
  String get textHint => 'Metninizi yazın';

  @override
  String get overlayDelete => 'Sil';

  @override
  String get imageTooLarge => 'Resim açılamadı';

  @override
  String get signatureTitle => 'İmza';

  @override
  String get signatureNew => 'Yeni imza';

  @override
  String get signatureDrawHint =>
      'Parmağınız, fareniz veya kaleminizle imzalayın';

  @override
  String get signatureClear => 'Temizle';

  @override
  String get signatureSaveForLater => 'Sonra kullanmak için kaydet';

  @override
  String get signatureUse => 'Kullan';

  @override
  String get signatureSaved => 'Kayıtlı imzalar';

  @override
  String get signatureNone => 'Henüz kayıtlı imza yok';

  @override
  String get signatureDelete => 'İmzayı sil';
}
