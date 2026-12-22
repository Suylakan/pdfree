import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_tr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('tr'),
  ];

  /// Uygulama adı
  ///
  /// In tr, this message translates to:
  /// **'PDFree'**
  String get appTitle;

  /// No description provided for @homeTagline.
  ///
  /// In tr, this message translates to:
  /// **'Ücretsiz. Filigransız. Tamamen cihazınızda.'**
  String get homeTagline;

  /// No description provided for @homeOpenPdf.
  ///
  /// In tr, this message translates to:
  /// **'PDF Aç'**
  String get homeOpenPdf;

  /// No description provided for @homeDropHint.
  ///
  /// In tr, this message translates to:
  /// **'veya PDF dosyasını buraya sürükleyin'**
  String get homeDropHint;

  /// No description provided for @homeRecentFiles.
  ///
  /// In tr, this message translates to:
  /// **'Son açılanlar'**
  String get homeRecentFiles;

  /// No description provided for @homeNoRecentFiles.
  ///
  /// In tr, this message translates to:
  /// **'Henüz açılmış bir dosya yok'**
  String get homeNoRecentFiles;

  /// No description provided for @homeClearRecent.
  ///
  /// In tr, this message translates to:
  /// **'Listeyi temizle'**
  String get homeClearRecent;

  /// No description provided for @homeRemoveRecent.
  ///
  /// In tr, this message translates to:
  /// **'Listeden kaldır'**
  String get homeRemoveRecent;

  /// No description provided for @homeFileMissing.
  ///
  /// In tr, this message translates to:
  /// **'Dosya bulunamadı. Taşınmış ya da silinmiş olabilir.'**
  String get homeFileMissing;

  /// No description provided for @openingDocument.
  ///
  /// In tr, this message translates to:
  /// **'Belge açılıyor…'**
  String get openingDocument;

  /// No description provided for @errorOpenFailed.
  ///
  /// In tr, this message translates to:
  /// **'Dosya açılamadı'**
  String get errorOpenFailed;

  /// No description provided for @errorNotPdf.
  ///
  /// In tr, this message translates to:
  /// **'Bu dosya geçerli bir PDF değil'**
  String get errorNotPdf;

  /// No description provided for @errorDropNotPdf.
  ///
  /// In tr, this message translates to:
  /// **'Yalnızca PDF dosyaları açılabilir'**
  String get errorDropNotPdf;

  /// No description provided for @passwordTitle.
  ///
  /// In tr, this message translates to:
  /// **'Şifreli belge'**
  String get passwordTitle;

  /// No description provided for @passwordMessage.
  ///
  /// In tr, this message translates to:
  /// **'{fileName} dosyası şifreli. Açmak için şifreyi girin.'**
  String passwordMessage(String fileName);

  /// No description provided for @passwordLabel.
  ///
  /// In tr, this message translates to:
  /// **'Şifre'**
  String get passwordLabel;

  /// No description provided for @passwordWrong.
  ///
  /// In tr, this message translates to:
  /// **'Şifre yanlış. Tekrar deneyin.'**
  String get passwordWrong;

  /// No description provided for @passwordShow.
  ///
  /// In tr, this message translates to:
  /// **'Şifreyi göster'**
  String get passwordShow;

  /// No description provided for @passwordHide.
  ///
  /// In tr, this message translates to:
  /// **'Şifreyi gizle'**
  String get passwordHide;

  /// No description provided for @actionOpen.
  ///
  /// In tr, this message translates to:
  /// **'Aç'**
  String get actionOpen;

  /// No description provided for @actionCancel.
  ///
  /// In tr, this message translates to:
  /// **'İptal'**
  String get actionCancel;

  /// No description provided for @actionClose.
  ///
  /// In tr, this message translates to:
  /// **'Kapat'**
  String get actionClose;

  /// No description provided for @viewerZoomIn.
  ///
  /// In tr, this message translates to:
  /// **'Yakınlaştır'**
  String get viewerZoomIn;

  /// No description provided for @viewerZoomOut.
  ///
  /// In tr, this message translates to:
  /// **'Uzaklaştır'**
  String get viewerZoomOut;

  /// No description provided for @viewerFitPage.
  ///
  /// In tr, this message translates to:
  /// **'Sayfaya sığdır'**
  String get viewerFitPage;

  /// No description provided for @viewerPages.
  ///
  /// In tr, this message translates to:
  /// **'Sayfalar'**
  String get viewerPages;

  /// No description provided for @viewerPageIndicator.
  ///
  /// In tr, this message translates to:
  /// **'{current} / {total}'**
  String viewerPageIndicator(int current, int total);

  /// No description provided for @viewerGoToPage.
  ///
  /// In tr, this message translates to:
  /// **'Sayfaya git'**
  String get viewerGoToPage;

  /// No description provided for @viewerCloseDocument.
  ///
  /// In tr, this message translates to:
  /// **'Belgeyi kapat'**
  String get viewerCloseDocument;

  /// No description provided for @viewerDocumentInfo.
  ///
  /// In tr, this message translates to:
  /// **'Belge bilgisi'**
  String get viewerDocumentInfo;

  /// No description provided for @viewerShowThumbnails.
  ///
  /// In tr, this message translates to:
  /// **'Küçük resimleri göster'**
  String get viewerShowThumbnails;

  /// No description provided for @viewerHideThumbnails.
  ///
  /// In tr, this message translates to:
  /// **'Küçük resimleri gizle'**
  String get viewerHideThumbnails;

  /// No description provided for @infoFileName.
  ///
  /// In tr, this message translates to:
  /// **'Dosya adı'**
  String get infoFileName;

  /// No description provided for @infoLocation.
  ///
  /// In tr, this message translates to:
  /// **'Konum'**
  String get infoLocation;

  /// No description provided for @infoPageCount.
  ///
  /// In tr, this message translates to:
  /// **'Sayfa sayısı'**
  String get infoPageCount;

  /// No description provided for @infoFileSize.
  ///
  /// In tr, this message translates to:
  /// **'Boyut'**
  String get infoFileSize;

  /// No description provided for @infoEncrypted.
  ///
  /// In tr, this message translates to:
  /// **'Şifreli'**
  String get infoEncrypted;

  /// No description provided for @yes.
  ///
  /// In tr, this message translates to:
  /// **'Evet'**
  String get yes;

  /// No description provided for @no.
  ///
  /// In tr, this message translates to:
  /// **'Hayır'**
  String get no;

  /// No description provided for @pageCount.
  ///
  /// In tr, this message translates to:
  /// **'{count, plural, =1{1 sayfa} other{{count} sayfa}}'**
  String pageCount(int count);

  /// No description provided for @settingsTheme.
  ///
  /// In tr, this message translates to:
  /// **'Tema'**
  String get settingsTheme;

  /// No description provided for @themeSystem.
  ///
  /// In tr, this message translates to:
  /// **'Sistem'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In tr, this message translates to:
  /// **'Açık'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In tr, this message translates to:
  /// **'Koyu'**
  String get themeDark;

  /// No description provided for @aboutLicenses.
  ///
  /// In tr, this message translates to:
  /// **'Lisanslar'**
  String get aboutLicenses;

  /// No description provided for @actionSave.
  ///
  /// In tr, this message translates to:
  /// **'Kaydet'**
  String get actionSave;

  /// No description provided for @actionSaveAs.
  ///
  /// In tr, this message translates to:
  /// **'Farklı kaydet'**
  String get actionSaveAs;

  /// No description provided for @actionSaveCopy.
  ///
  /// In tr, this message translates to:
  /// **'Kopya olarak kaydet'**
  String get actionSaveCopy;

  /// No description provided for @actionOverwrite.
  ///
  /// In tr, this message translates to:
  /// **'Üzerine yaz'**
  String get actionOverwrite;

  /// No description provided for @actionDontSave.
  ///
  /// In tr, this message translates to:
  /// **'Kaydetme'**
  String get actionDontSave;

  /// No description provided for @actionDelete.
  ///
  /// In tr, this message translates to:
  /// **'Sil'**
  String get actionDelete;

  /// No description provided for @actionDone.
  ///
  /// In tr, this message translates to:
  /// **'Bitti'**
  String get actionDone;

  /// No description provided for @actionUndo.
  ///
  /// In tr, this message translates to:
  /// **'Geri al'**
  String get actionUndo;

  /// No description provided for @actionRedo.
  ///
  /// In tr, this message translates to:
  /// **'Yinele'**
  String get actionRedo;

  /// No description provided for @actionEdit.
  ///
  /// In tr, this message translates to:
  /// **'Düzenle'**
  String get actionEdit;

  /// No description provided for @actionAdd.
  ///
  /// In tr, this message translates to:
  /// **'Ekle'**
  String get actionAdd;

  /// No description provided for @unsavedMark.
  ///
  /// In tr, this message translates to:
  /// **'Kaydedilmemiş değişiklikler var'**
  String get unsavedMark;

  /// No description provided for @saveOverwriteTitle.
  ///
  /// In tr, this message translates to:
  /// **'Orijinal dosyanın üzerine yazılsın mı?'**
  String get saveOverwriteTitle;

  /// No description provided for @saveOverwriteMessage.
  ///
  /// In tr, this message translates to:
  /// **'{fileName} dosyası değiştirilecek. Bu işlem geri alınamaz.'**
  String saveOverwriteMessage(String fileName);

  /// No description provided for @saveEncryptedWarning.
  ///
  /// In tr, this message translates to:
  /// **'Not: Bu belge şifreliydi. Kaydedilen dosya şifresiz olacak.'**
  String get saveEncryptedWarning;

  /// No description provided for @unsavedTitle.
  ///
  /// In tr, this message translates to:
  /// **'Değişiklikler kaydedilsin mi?'**
  String get unsavedTitle;

  /// No description provided for @unsavedMessage.
  ///
  /// In tr, this message translates to:
  /// **'{fileName} dosyasında kaydedilmemiş değişiklikler var.'**
  String unsavedMessage(String fileName);

  /// No description provided for @savingDocument.
  ///
  /// In tr, this message translates to:
  /// **'Kaydediliyor…'**
  String get savingDocument;

  /// No description provided for @savedMessage.
  ///
  /// In tr, this message translates to:
  /// **'Kaydedildi'**
  String get savedMessage;

  /// No description provided for @saveFailed.
  ///
  /// In tr, this message translates to:
  /// **'Kaydedilemedi'**
  String get saveFailed;

  /// No description provided for @saveFailedLocked.
  ///
  /// In tr, this message translates to:
  /// **'Kaydedilemedi: dosya başka bir uygulamada açık olabilir. Kopya olarak kaydetmeyi deneyin.'**
  String get saveFailedLocked;

  /// No description provided for @saveCannotOverwriteOpen.
  ///
  /// In tr, this message translates to:
  /// **'Açık bir kaynak dosyanın üzerine bu yolla yazılamaz.'**
  String get saveCannotOverwriteOpen;

  /// No description provided for @saveRecovered.
  ///
  /// In tr, this message translates to:
  /// **'Kaydedilemedi. Düzenlemeleriniz şu dosyada korundu: {path}'**
  String saveRecovered(String path);

  /// No description provided for @exportedMessage.
  ///
  /// In tr, this message translates to:
  /// **'{fileName} oluşturuldu'**
  String exportedMessage(String fileName);

  /// No description provided for @pagesOrganize.
  ///
  /// In tr, this message translates to:
  /// **'Sayfaları düzenle'**
  String get pagesOrganize;

  /// No description provided for @pagesSelectAll.
  ///
  /// In tr, this message translates to:
  /// **'Tümünü seç'**
  String get pagesSelectAll;

  /// No description provided for @pagesClearSelection.
  ///
  /// In tr, this message translates to:
  /// **'Seçimi kaldır'**
  String get pagesClearSelection;

  /// No description provided for @pagesRotateLeft.
  ///
  /// In tr, this message translates to:
  /// **'Sola döndür'**
  String get pagesRotateLeft;

  /// No description provided for @pagesRotateRight.
  ///
  /// In tr, this message translates to:
  /// **'Sağa döndür'**
  String get pagesRotateRight;

  /// No description provided for @pagesDelete.
  ///
  /// In tr, this message translates to:
  /// **'Sayfaları sil'**
  String get pagesDelete;

  /// No description provided for @pagesExtract.
  ///
  /// In tr, this message translates to:
  /// **'Ayrı PDF olarak kaydet'**
  String get pagesExtract;

  /// No description provided for @pagesInsertPdf.
  ///
  /// In tr, this message translates to:
  /// **'PDF ekle (birleştir)'**
  String get pagesInsertPdf;

  /// No description provided for @pagesSelected.
  ///
  /// In tr, this message translates to:
  /// **'{count, plural, =1{1 sayfa seçili} other{{count} sayfa seçili}}'**
  String pagesSelected(int count);

  /// No description provided for @pagesCannotDeleteAll.
  ///
  /// In tr, this message translates to:
  /// **'Belgede en az bir sayfa kalmalı'**
  String get pagesCannotDeleteAll;

  /// No description provided for @pagesDragHint.
  ///
  /// In tr, this message translates to:
  /// **'Sıralamak için sayfaları sürükleyin'**
  String get pagesDragHint;

  /// No description provided for @mergingDocument.
  ///
  /// In tr, this message translates to:
  /// **'Belge ekleniyor…'**
  String get mergingDocument;

  /// No description provided for @toolSelect.
  ///
  /// In tr, this message translates to:
  /// **'Seç ve taşı'**
  String get toolSelect;

  /// No description provided for @toolHighlight.
  ///
  /// In tr, this message translates to:
  /// **'Vurgula'**
  String get toolHighlight;

  /// No description provided for @toolUnderline.
  ///
  /// In tr, this message translates to:
  /// **'Altını çiz'**
  String get toolUnderline;

  /// No description provided for @toolStrikeout.
  ///
  /// In tr, this message translates to:
  /// **'Üstünü çiz'**
  String get toolStrikeout;

  /// No description provided for @toolInk.
  ///
  /// In tr, this message translates to:
  /// **'Kalem'**
  String get toolInk;

  /// No description provided for @toolNote.
  ///
  /// In tr, this message translates to:
  /// **'Not'**
  String get toolNote;

  /// No description provided for @toolText.
  ///
  /// In tr, this message translates to:
  /// **'Metin'**
  String get toolText;

  /// No description provided for @toolImage.
  ///
  /// In tr, this message translates to:
  /// **'Resim'**
  String get toolImage;

  /// No description provided for @toolSignature.
  ///
  /// In tr, this message translates to:
  /// **'İmza'**
  String get toolSignature;

  /// No description provided for @toolAnnotate.
  ///
  /// In tr, this message translates to:
  /// **'İşaretle'**
  String get toolAnnotate;

  /// No description provided for @toolColor.
  ///
  /// In tr, this message translates to:
  /// **'Renk'**
  String get toolColor;

  /// No description provided for @toolThickness.
  ///
  /// In tr, this message translates to:
  /// **'Kalınlık'**
  String get toolThickness;

  /// No description provided for @toolFontSize.
  ///
  /// In tr, this message translates to:
  /// **'Yazı boyutu'**
  String get toolFontSize;

  /// No description provided for @toolOptions.
  ///
  /// In tr, this message translates to:
  /// **'Araç seçenekleri'**
  String get toolOptions;

  /// No description provided for @toolHintInk.
  ///
  /// In tr, this message translates to:
  /// **'Çizmek için sürükleyin'**
  String get toolHintInk;

  /// No description provided for @toolHintMarkup.
  ///
  /// In tr, this message translates to:
  /// **'Metnin üzerinden sürükleyin'**
  String get toolHintMarkup;

  /// No description provided for @toolHintTap.
  ///
  /// In tr, this message translates to:
  /// **'Eklemek için sayfaya dokunun'**
  String get toolHintTap;

  /// No description provided for @noteTitle.
  ///
  /// In tr, this message translates to:
  /// **'Not'**
  String get noteTitle;

  /// No description provided for @noteHint.
  ///
  /// In tr, this message translates to:
  /// **'Notunuzu yazın'**
  String get noteHint;

  /// No description provided for @textTitle.
  ///
  /// In tr, this message translates to:
  /// **'Metin'**
  String get textTitle;

  /// No description provided for @textHint.
  ///
  /// In tr, this message translates to:
  /// **'Metninizi yazın'**
  String get textHint;

  /// No description provided for @overlayDelete.
  ///
  /// In tr, this message translates to:
  /// **'Sil'**
  String get overlayDelete;

  /// No description provided for @imageTooLarge.
  ///
  /// In tr, this message translates to:
  /// **'Resim açılamadı'**
  String get imageTooLarge;

  /// No description provided for @signatureTitle.
  ///
  /// In tr, this message translates to:
  /// **'İmza'**
  String get signatureTitle;

  /// No description provided for @signatureNew.
  ///
  /// In tr, this message translates to:
  /// **'Yeni imza'**
  String get signatureNew;

  /// No description provided for @signatureDrawHint.
  ///
  /// In tr, this message translates to:
  /// **'Parmağınız, fareniz veya kaleminizle imzalayın'**
  String get signatureDrawHint;

  /// No description provided for @signatureClear.
  ///
  /// In tr, this message translates to:
  /// **'Temizle'**
  String get signatureClear;

  /// No description provided for @signatureSaveForLater.
  ///
  /// In tr, this message translates to:
  /// **'Sonra kullanmak için kaydet'**
  String get signatureSaveForLater;

  /// No description provided for @signatureUse.
  ///
  /// In tr, this message translates to:
  /// **'Kullan'**
  String get signatureUse;

  /// No description provided for @signatureSaved.
  ///
  /// In tr, this message translates to:
  /// **'Kayıtlı imzalar'**
  String get signatureSaved;

  /// No description provided for @signatureNone.
  ///
  /// In tr, this message translates to:
  /// **'Henüz kayıtlı imza yok'**
  String get signatureNone;

  /// No description provided for @signatureDelete.
  ///
  /// In tr, this message translates to:
  /// **'İmzayı sil'**
  String get signatureDelete;

  /// No description provided for @formBanner.
  ///
  /// In tr, this message translates to:
  /// **'Bu belgede doldurulabilir form alanları var. Doldurmak için alanlara dokunun.'**
  String get formBanner;

  /// No description provided for @formHighlight.
  ///
  /// In tr, this message translates to:
  /// **'Alanları vurgula'**
  String get formHighlight;

  /// No description provided for @menuMore.
  ///
  /// In tr, this message translates to:
  /// **'Diğer işlemler'**
  String get menuMore;

  /// No description provided for @securityProtect.
  ///
  /// In tr, this message translates to:
  /// **'Şifre ile koru'**
  String get securityProtect;

  /// No description provided for @securityChange.
  ///
  /// In tr, this message translates to:
  /// **'Şifreyi değiştir'**
  String get securityChange;

  /// No description provided for @securityRemove.
  ///
  /// In tr, this message translates to:
  /// **'Şifreyi kaldır'**
  String get securityRemove;

  /// No description provided for @securityTitle.
  ///
  /// In tr, this message translates to:
  /// **'Belgeyi şifrele'**
  String get securityTitle;

  /// No description provided for @securityMessage.
  ///
  /// In tr, this message translates to:
  /// **'Kaydedilen dosya bu şifre olmadan açılamaz. Şifreyi unutursanız dosya kurtarılamaz.'**
  String get securityMessage;

  /// No description provided for @securityPassword.
  ///
  /// In tr, this message translates to:
  /// **'Şifre'**
  String get securityPassword;

  /// No description provided for @securityConfirm.
  ///
  /// In tr, this message translates to:
  /// **'Şifreyi tekrarla'**
  String get securityConfirm;

  /// No description provided for @securityMismatch.
  ///
  /// In tr, this message translates to:
  /// **'Şifreler aynı değil'**
  String get securityMismatch;

  /// No description provided for @securityTooShort.
  ///
  /// In tr, this message translates to:
  /// **'En az 4 karakter girin'**
  String get securityTooShort;

  /// No description provided for @securitySet.
  ///
  /// In tr, this message translates to:
  /// **'Şifre ayarlandı. Kaydettiğinizde uygulanacak.'**
  String get securitySet;

  /// No description provided for @securityRemoved.
  ///
  /// In tr, this message translates to:
  /// **'Şifre kaldırıldı. Kaydettiğinizde uygulanacak.'**
  String get securityRemoved;

  /// No description provided for @securityProtectedBadge.
  ///
  /// In tr, this message translates to:
  /// **'Şifreli (AES-256)'**
  String get securityProtectedBadge;

  /// No description provided for @actionApply.
  ///
  /// In tr, this message translates to:
  /// **'Uygula'**
  String get actionApply;

  /// No description provided for @compressTitle.
  ///
  /// In tr, this message translates to:
  /// **'PDF\'i sıkıştır'**
  String get compressTitle;

  /// No description provided for @compressHigh.
  ///
  /// In tr, this message translates to:
  /// **'Yüksek kalite'**
  String get compressHigh;

  /// No description provided for @compressHighHint.
  ///
  /// In tr, this message translates to:
  /// **'Az küçültür; görüntüler neredeyse aynı kalır'**
  String get compressHighHint;

  /// No description provided for @compressBalanced.
  ///
  /// In tr, this message translates to:
  /// **'Dengeli (önerilen)'**
  String get compressBalanced;

  /// No description provided for @compressBalancedHint.
  ///
  /// In tr, this message translates to:
  /// **'Ekranda ve baskıda iyi görünür'**
  String get compressBalancedHint;

  /// No description provided for @compressSmall.
  ///
  /// In tr, this message translates to:
  /// **'En küçük dosya'**
  String get compressSmall;

  /// No description provided for @compressSmallHint.
  ///
  /// In tr, this message translates to:
  /// **'E-posta ve mesaj için; görüntü kalitesi belirgin düşer'**
  String get compressSmallHint;

  /// No description provided for @compressAction.
  ///
  /// In tr, this message translates to:
  /// **'Sıkıştır'**
  String get compressAction;

  /// No description provided for @compressing.
  ///
  /// In tr, this message translates to:
  /// **'Sıkıştırılıyor…'**
  String get compressing;

  /// No description provided for @compressResult.
  ///
  /// In tr, this message translates to:
  /// **'{before} → {after} (%{percent} küçüldü)'**
  String compressResult(String before, String after, int percent);

  /// No description provided for @compressNoGain.
  ///
  /// In tr, this message translates to:
  /// **'Dosya zaten iyi sıkıştırılmış; daha fazla küçültülemedi.'**
  String get compressNoGain;

  /// No description provided for @compressSaveAs.
  ///
  /// In tr, this message translates to:
  /// **'Sıkıştırılmış kopyayı kaydet'**
  String get compressSaveAs;

  /// No description provided for @exportImages.
  ///
  /// In tr, this message translates to:
  /// **'Resim olarak kaydet'**
  String get exportImages;

  /// No description provided for @exportImagesTitle.
  ///
  /// In tr, this message translates to:
  /// **'Sayfaları resim olarak kaydet'**
  String get exportImagesTitle;

  /// No description provided for @exportPages.
  ///
  /// In tr, this message translates to:
  /// **'Sayfalar'**
  String get exportPages;

  /// No description provided for @exportAllPages.
  ///
  /// In tr, this message translates to:
  /// **'Tüm sayfalar ({count})'**
  String exportAllPages(int count);

  /// No description provided for @exportCurrentPage.
  ///
  /// In tr, this message translates to:
  /// **'Geçerli sayfa ({page})'**
  String exportCurrentPage(int page);

  /// No description provided for @exportFormat.
  ///
  /// In tr, this message translates to:
  /// **'Biçim'**
  String get exportFormat;

  /// No description provided for @exportResolution.
  ///
  /// In tr, this message translates to:
  /// **'Çözünürlük'**
  String get exportResolution;

  /// No description provided for @exportDpiScreen.
  ///
  /// In tr, this message translates to:
  /// **'Ekran'**
  String get exportDpiScreen;

  /// No description provided for @exportDpiStandard.
  ///
  /// In tr, this message translates to:
  /// **'Standart'**
  String get exportDpiStandard;

  /// No description provided for @exportDpiHigh.
  ///
  /// In tr, this message translates to:
  /// **'Yüksek'**
  String get exportDpiHigh;

  /// No description provided for @exportProgress.
  ///
  /// In tr, this message translates to:
  /// **'Sayfa {done}/{total} hazırlanıyor…'**
  String exportProgress(int done, int total);

  /// No description provided for @exportImagesDone.
  ///
  /// In tr, this message translates to:
  /// **'{count} resim kaydedildi'**
  String exportImagesDone(int count);

  /// No description provided for @exportImagesFailed.
  ///
  /// In tr, this message translates to:
  /// **'Resimler kaydedilemedi'**
  String get exportImagesFailed;

  /// No description provided for @homeTools.
  ///
  /// In tr, this message translates to:
  /// **'Araçlar'**
  String get homeTools;

  /// No description provided for @homeImagesToPdf.
  ///
  /// In tr, this message translates to:
  /// **'Resimlerden PDF'**
  String get homeImagesToPdf;

  /// No description provided for @homeImagesToPdfHint.
  ///
  /// In tr, this message translates to:
  /// **'Fotoğrafları tek bir PDF\'te birleştirin'**
  String get homeImagesToPdfHint;

  /// No description provided for @homeScan.
  ///
  /// In tr, this message translates to:
  /// **'Belge tara'**
  String get homeScan;

  /// No description provided for @homeScanHint.
  ///
  /// In tr, this message translates to:
  /// **'Kamerayla kâğıt belgeyi PDF\'e çevirin'**
  String get homeScanHint;

  /// No description provided for @convertTitle.
  ///
  /// In tr, this message translates to:
  /// **'Resimlerden PDF'**
  String get convertTitle;

  /// No description provided for @convertAddImages.
  ///
  /// In tr, this message translates to:
  /// **'Resim ekle'**
  String get convertAddImages;

  /// No description provided for @convertAddScan.
  ///
  /// In tr, this message translates to:
  /// **'Tara'**
  String get convertAddScan;

  /// No description provided for @convertCreate.
  ///
  /// In tr, this message translates to:
  /// **'PDF oluştur'**
  String get convertCreate;

  /// No description provided for @convertEmpty.
  ///
  /// In tr, this message translates to:
  /// **'Başlamak için resim ekleyin ya da belge tarayın.'**
  String get convertEmpty;

  /// No description provided for @convertPageSize.
  ///
  /// In tr, this message translates to:
  /// **'Sayfa boyutu'**
  String get convertPageSize;

  /// No description provided for @convertFitImage.
  ///
  /// In tr, this message translates to:
  /// **'Resme uy'**
  String get convertFitImage;

  /// No description provided for @convertMargin.
  ///
  /// In tr, this message translates to:
  /// **'Kenar boşluğu'**
  String get convertMargin;

  /// No description provided for @convertMarginNone.
  ///
  /// In tr, this message translates to:
  /// **'Yok'**
  String get convertMarginNone;

  /// No description provided for @convertMarginSmall.
  ///
  /// In tr, this message translates to:
  /// **'Dar'**
  String get convertMarginSmall;

  /// No description provided for @convertMarginNormal.
  ///
  /// In tr, this message translates to:
  /// **'Normal'**
  String get convertMarginNormal;

  /// No description provided for @convertCreating.
  ///
  /// In tr, this message translates to:
  /// **'PDF oluşturuluyor…'**
  String get convertCreating;

  /// No description provided for @convertEdit.
  ///
  /// In tr, this message translates to:
  /// **'Kırp ve düzelt'**
  String get convertEdit;

  /// No description provided for @convertRemove.
  ///
  /// In tr, this message translates to:
  /// **'Kaldır'**
  String get convertRemove;

  /// No description provided for @convertFailed.
  ///
  /// In tr, this message translates to:
  /// **'PDF oluşturulamadı'**
  String get convertFailed;

  /// No description provided for @convertImageFailed.
  ///
  /// In tr, this message translates to:
  /// **'Bazı resimler açılamadı'**
  String get convertImageFailed;

  /// No description provided for @convertDiscardTitle.
  ///
  /// In tr, this message translates to:
  /// **'Sayfalar silinsin mi?'**
  String get convertDiscardTitle;

  /// No description provided for @convertDiscardMessage.
  ///
  /// In tr, this message translates to:
  /// **'Eklediğiniz resimler kaybolacak.'**
  String get convertDiscardMessage;

  /// No description provided for @convertDiscard.
  ///
  /// In tr, this message translates to:
  /// **'Sil'**
  String get convertDiscard;

  /// No description provided for @untitledScan.
  ///
  /// In tr, this message translates to:
  /// **'Taranan belge'**
  String get untitledScan;

  /// No description provided for @untitledImages.
  ///
  /// In tr, this message translates to:
  /// **'Resimlerden PDF'**
  String get untitledImages;

  /// No description provided for @scanFilterOriginal.
  ///
  /// In tr, this message translates to:
  /// **'Orijinal'**
  String get scanFilterOriginal;

  /// No description provided for @scanFilterEnhanced.
  ///
  /// In tr, this message translates to:
  /// **'Belge'**
  String get scanFilterEnhanced;

  /// No description provided for @scanFilterGrayscale.
  ///
  /// In tr, this message translates to:
  /// **'Gri'**
  String get scanFilterGrayscale;

  /// No description provided for @scanFilterBlackWhite.
  ///
  /// In tr, this message translates to:
  /// **'Siyah-beyaz'**
  String get scanFilterBlackWhite;

  /// No description provided for @scanRotate.
  ///
  /// In tr, this message translates to:
  /// **'Döndür'**
  String get scanRotate;

  /// No description provided for @scanFullImage.
  ///
  /// In tr, this message translates to:
  /// **'Tüm resim'**
  String get scanFullImage;

  /// No description provided for @scanAutoDetect.
  ///
  /// In tr, this message translates to:
  /// **'Kenarları bul'**
  String get scanAutoDetect;

  /// No description provided for @scanNotDetected.
  ///
  /// In tr, this message translates to:
  /// **'Belge kenarları bulunamadı; köşeleri sürükleyin.'**
  String get scanNotDetected;

  /// No description provided for @scanNoCamera.
  ///
  /// In tr, this message translates to:
  /// **'Kamera açılamadı'**
  String get scanNoCamera;

  /// No description provided for @securityTooLong.
  ///
  /// In tr, this message translates to:
  /// **'Şifre çok uzun (en fazla 127 bayt; Türkçe harfler 2 sayılır)'**
  String get securityTooLong;

  /// No description provided for @fileTooLargeToSave.
  ///
  /// In tr, this message translates to:
  /// **'Dosya bu cihazda tek seferde kaydedilemeyecek kadar büyük ({size}). Daha az sayfa ya da daha düşük çözünürlük seçin.'**
  String fileTooLargeToSave(String size);

  /// No description provided for @compressResultSize.
  ///
  /// In tr, this message translates to:
  /// **'Sıkıştırılmış belge: {size}'**
  String compressResultSize(String size);

  /// No description provided for @saveSourceChanged.
  ///
  /// In tr, this message translates to:
  /// **'Dosya açıkken başka bir uygulama tarafından değiştirildi. Bozuk bir dosya oluşmaması için kaydedilmedi; belgeyi kapatıp yeniden açın.'**
  String get saveSourceChanged;

  /// No description provided for @ocrAction.
  ///
  /// In tr, this message translates to:
  /// **'Metni tanı (OCR)'**
  String get ocrAction;

  /// No description provided for @ocrTitle.
  ///
  /// In tr, this message translates to:
  /// **'Metni tanı'**
  String get ocrTitle;

  /// No description provided for @ocrHint.
  ///
  /// In tr, this message translates to:
  /// **'Taranmış sayfalardaki yazılar cihazınızda okunur; kaydettiğinizde belge aranabilir ve kopyalanabilir olur.'**
  String get ocrHint;

  /// No description provided for @ocrPagesWithoutText.
  ///
  /// In tr, this message translates to:
  /// **'Metni olmayan sayfalar'**
  String get ocrPagesWithoutText;

  /// No description provided for @ocrCurrentPage.
  ///
  /// In tr, this message translates to:
  /// **'Geçerli sayfa ({page})'**
  String ocrCurrentPage(int page);

  /// No description provided for @ocrAllPages.
  ///
  /// In tr, this message translates to:
  /// **'Tüm sayfalar ({count})'**
  String ocrAllPages(int count);

  /// No description provided for @ocrRun.
  ///
  /// In tr, this message translates to:
  /// **'Tanı'**
  String get ocrRun;

  /// No description provided for @ocrPreparing.
  ///
  /// In tr, this message translates to:
  /// **'Sayfalar inceleniyor…'**
  String get ocrPreparing;

  /// No description provided for @ocrProgress.
  ///
  /// In tr, this message translates to:
  /// **'Sayfa {done}/{total} okunuyor…'**
  String ocrProgress(int done, int total);

  /// No description provided for @ocrDone.
  ///
  /// In tr, this message translates to:
  /// **'{pages} sayfada {lines} satır tanındı. Kaydettiğinizde aranabilir olur.'**
  String ocrDone(int pages, int lines);

  /// No description provided for @ocrNothing.
  ///
  /// In tr, this message translates to:
  /// **'Tanınacak metin bulunamadı.'**
  String get ocrNothing;

  /// No description provided for @ocrAllHaveText.
  ///
  /// In tr, this message translates to:
  /// **'Tüm sayfalarda zaten seçilebilir metin var.'**
  String get ocrAllHaveText;

  /// No description provided for @ocrFailed.
  ///
  /// In tr, this message translates to:
  /// **'Metin tanınamadı'**
  String get ocrFailed;

  /// No description provided for @ocrShowText.
  ///
  /// In tr, this message translates to:
  /// **'Metni göster'**
  String get ocrShowText;

  /// No description provided for @ocrTextTitle.
  ///
  /// In tr, this message translates to:
  /// **'Belgenin metni'**
  String get ocrTextTitle;

  /// No description provided for @ocrPageHeader.
  ///
  /// In tr, this message translates to:
  /// **'— Sayfa {page} —'**
  String ocrPageHeader(int page);

  /// No description provided for @ocrCopy.
  ///
  /// In tr, this message translates to:
  /// **'Tümünü kopyala'**
  String get ocrCopy;

  /// No description provided for @ocrCopied.
  ///
  /// In tr, this message translates to:
  /// **'Metin panoya kopyalandı'**
  String get ocrCopied;

  /// No description provided for @convertOcr.
  ///
  /// In tr, this message translates to:
  /// **'Metni tanı (aranabilir PDF)'**
  String get convertOcr;

  /// No description provided for @documentTextAction.
  ///
  /// In tr, this message translates to:
  /// **'Metni göster ve kopyala'**
  String get documentTextAction;

  /// No description provided for @documentTextLoading.
  ///
  /// In tr, this message translates to:
  /// **'Metin hazırlanıyor…'**
  String get documentTextLoading;

  /// No description provided for @documentTextEmpty.
  ///
  /// In tr, this message translates to:
  /// **'Belgede seçilebilir metin yok. “Metni tanı (OCR)” ile okutabilirsiniz.'**
  String get documentTextEmpty;

  /// No description provided for @documentTextTruncated.
  ///
  /// In tr, this message translates to:
  /// **'Metnin ilk kısmı gösteriliyor; “Tümünü kopyala” hepsini kopyalar.'**
  String get documentTextTruncated;

  /// No description provided for @ocrAllPagesHint.
  ///
  /// In tr, this message translates to:
  /// **'Zaten seçilebilir olan yazılar ikinci kez eklenmez'**
  String get ocrAllPagesHint;

  /// No description provided for @toolEditText.
  ///
  /// In tr, this message translates to:
  /// **'Metni düzenle'**
  String get toolEditText;

  /// No description provided for @toolHintEditText.
  ///
  /// In tr, this message translates to:
  /// **'Düzenlemek istediğiniz satıra dokunun'**
  String get toolHintEditText;

  /// No description provided for @editTextLoading.
  ///
  /// In tr, this message translates to:
  /// **'Sayfadaki metin okunuyor…'**
  String get editTextLoading;

  /// No description provided for @editTextNoText.
  ///
  /// In tr, this message translates to:
  /// **'Bu sayfada düzenlenebilir metin yok. Taranmış sayfalar için “Metni tanı (OCR)” kullanın.'**
  String get editTextNoText;

  /// No description provided for @editTextNoLine.
  ///
  /// In tr, this message translates to:
  /// **'Burada düzenlenebilir bir satır yok'**
  String get editTextNoLine;

  /// No description provided for @editTextDialogTitle.
  ///
  /// In tr, this message translates to:
  /// **'Satırı düzenle'**
  String get editTextDialogTitle;

  /// No description provided for @editTextHint.
  ///
  /// In tr, this message translates to:
  /// **'Enter: uygula · Esc: vazgeç'**
  String get editTextHint;

  /// No description provided for @saveTextEditUnsupported.
  ///
  /// In tr, this message translates to:
  /// **'{page}. sayfadaki metin, bu PDF\'in yapısı nedeniyle güvenle değiştirilemiyor. Sayfa bozulmasın diye kaydedilmedi; o sayfadaki metin düzenlemesini geri alıp tekrar kaydedin.'**
  String saveTextEditUnsupported(int page);

  /// No description provided for @saveTextEditGlyph.
  ///
  /// In tr, this message translates to:
  /// **'Düzenlenen metindeki bazı karakterler (ör. simge, emoji) gömülü yazı tipinde yok. Bu karakterleri çıkarıp tekrar kaydedin.'**
  String get saveTextEditGlyph;

  /// No description provided for @saveTextEditMismatch.
  ///
  /// In tr, this message translates to:
  /// **'Düzenlenen metin dosyada bulunamadı (dosya dışarıda değişmiş olabilir). Belgeyi yeniden açıp tekrar deneyin.'**
  String get saveTextEditMismatch;

  /// No description provided for @editTextUnsupported.
  ///
  /// In tr, this message translates to:
  /// **'Yazı tipinde bulunmayan karakterler eklenmedi: {characters}'**
  String editTextUnsupported(String characters);

  /// No description provided for @editTextRestore.
  ///
  /// In tr, this message translates to:
  /// **'Özgün metne dön'**
  String get editTextRestore;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'tr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'tr':
      return AppLocalizationsTr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
