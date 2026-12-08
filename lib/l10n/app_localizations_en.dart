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

  @override
  String get actionSave => 'Save';

  @override
  String get actionSaveAs => 'Save as';

  @override
  String get actionSaveCopy => 'Save a copy';

  @override
  String get actionOverwrite => 'Overwrite';

  @override
  String get actionDontSave => 'Don\'t save';

  @override
  String get actionDelete => 'Delete';

  @override
  String get actionDone => 'Done';

  @override
  String get actionUndo => 'Undo';

  @override
  String get actionRedo => 'Redo';

  @override
  String get actionEdit => 'Edit';

  @override
  String get actionAdd => 'Add';

  @override
  String get unsavedMark => 'Unsaved changes';

  @override
  String get saveOverwriteTitle => 'Overwrite the original file?';

  @override
  String saveOverwriteMessage(String fileName) {
    return '$fileName will be replaced. This cannot be undone.';
  }

  @override
  String get saveEncryptedWarning =>
      'Note: this document was password protected. The saved file will not be.';

  @override
  String get unsavedTitle => 'Save changes?';

  @override
  String unsavedMessage(String fileName) {
    return '$fileName has unsaved changes.';
  }

  @override
  String get savingDocument => 'Saving…';

  @override
  String get savedMessage => 'Saved';

  @override
  String get saveFailed => 'Could not save';

  @override
  String get saveFailedLocked =>
      'Could not save: the file may be open in another app. Try saving a copy.';

  @override
  String get saveCannotOverwriteOpen =>
      'An open source file cannot be overwritten this way.';

  @override
  String saveRecovered(String path) {
    return 'Could not save. Your edits were kept in: $path';
  }

  @override
  String exportedMessage(String fileName) {
    return '$fileName created';
  }

  @override
  String get pagesOrganize => 'Organize pages';

  @override
  String get pagesSelectAll => 'Select all';

  @override
  String get pagesClearSelection => 'Clear selection';

  @override
  String get pagesRotateLeft => 'Rotate left';

  @override
  String get pagesRotateRight => 'Rotate right';

  @override
  String get pagesDelete => 'Delete pages';

  @override
  String get pagesExtract => 'Save as separate PDF';

  @override
  String get pagesInsertPdf => 'Insert PDF (merge)';

  @override
  String pagesSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages selected',
      one: '1 page selected',
    );
    return '$_temp0';
  }

  @override
  String get pagesCannotDeleteAll => 'The document must keep at least one page';

  @override
  String get pagesDragHint => 'Drag pages to reorder';

  @override
  String get mergingDocument => 'Inserting document…';

  @override
  String get toolSelect => 'Select and move';

  @override
  String get toolHighlight => 'Highlight';

  @override
  String get toolUnderline => 'Underline';

  @override
  String get toolStrikeout => 'Strikethrough';

  @override
  String get toolInk => 'Pen';

  @override
  String get toolNote => 'Note';

  @override
  String get toolText => 'Text';

  @override
  String get toolImage => 'Image';

  @override
  String get toolSignature => 'Signature';

  @override
  String get toolAnnotate => 'Annotate';

  @override
  String get toolColor => 'Color';

  @override
  String get toolThickness => 'Thickness';

  @override
  String get toolFontSize => 'Font size';

  @override
  String get toolOptions => 'Tool options';

  @override
  String get toolHintInk => 'Drag to draw';

  @override
  String get toolHintMarkup => 'Drag across the text';

  @override
  String get toolHintTap => 'Tap the page to add';

  @override
  String get noteTitle => 'Note';

  @override
  String get noteHint => 'Write your note';

  @override
  String get textTitle => 'Text';

  @override
  String get textHint => 'Type your text';

  @override
  String get overlayDelete => 'Delete';

  @override
  String get imageTooLarge => 'Could not open the image';

  @override
  String get signatureTitle => 'Signature';

  @override
  String get signatureNew => 'New signature';

  @override
  String get signatureDrawHint => 'Sign with your finger, mouse or pen';

  @override
  String get signatureClear => 'Clear';

  @override
  String get signatureSaveForLater => 'Save for later';

  @override
  String get signatureUse => 'Use';

  @override
  String get signatureSaved => 'Saved signatures';

  @override
  String get signatureNone => 'No saved signatures yet';

  @override
  String get signatureDelete => 'Delete signature';
}
