// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'PDFree';

  @override
  String get homeTagline => 'Free. No watermarks. Entirely on your device.';

  @override
  String get homeOpenPdf => 'Open PDF';

  @override
  String get homeDropHint => 'or drop a PDF file here';

  @override
  String get homeRecentFiles => 'Recent files';

  @override
  String get homeNoRecentFiles => 'No files opened yet';

  @override
  String get homeClearRecent => 'Clear list';

  @override
  String get homeRemoveRecent => 'Remove from list';

  @override
  String get homeFileMissing =>
      'File not found. It may have been moved or deleted.';

  @override
  String get openingDocument => 'Opening document…';

  @override
  String get errorOpenFailed => 'Could not open the file';

  @override
  String get errorNotPdf => 'This file is not a valid PDF';

  @override
  String get errorDropNotPdf => 'Only PDF files can be opened';

  @override
  String get passwordTitle => 'Protected document';

  @override
  String passwordMessage(String fileName) {
    return '$fileName is password protected. Enter the password to open it.';
  }

  @override
  String get passwordLabel => 'Password';

  @override
  String get passwordWrong => 'Wrong password. Try again.';

  @override
  String get passwordShow => 'Show password';

  @override
  String get passwordHide => 'Hide password';

  @override
  String get actionOpen => 'Open';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionClose => 'Close';

  @override
  String get viewerZoomIn => 'Zoom in';

  @override
  String get viewerZoomOut => 'Zoom out';

  @override
  String get viewerFitPage => 'Fit page';

  @override
  String get viewerPages => 'Pages';

  @override
  String viewerPageIndicator(int current, int total) {
    return '$current / $total';
  }

  @override
  String get viewerGoToPage => 'Go to page';

  @override
  String get viewerCloseDocument => 'Close document';

  @override
  String get viewerDocumentInfo => 'Document info';

  @override
  String get viewerShowThumbnails => 'Show thumbnails';

  @override
  String get viewerHideThumbnails => 'Hide thumbnails';

  @override
  String get infoFileName => 'File name';

  @override
  String get infoLocation => 'Location';

  @override
  String get infoPageCount => 'Pages';

  @override
  String get infoFileSize => 'Size';

  @override
  String get infoEncrypted => 'Encrypted';

  @override
  String get yes => 'Yes';

  @override
  String get no => 'No';

  @override
  String pageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$_temp0';
  }

  @override
  String get settingsTheme => 'Theme';

  @override
  String get themeSystem => 'System';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get aboutLicenses => 'Licenses';
}
