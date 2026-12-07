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
