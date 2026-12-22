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

  @override
  String get formBanner =>
      'This document has fillable form fields. Tap a field to fill it in.';

  @override
  String get formHighlight => 'Highlight fields';

  @override
  String get menuMore => 'More actions';

  @override
  String get securityProtect => 'Protect with password';

  @override
  String get securityChange => 'Change password';

  @override
  String get securityRemove => 'Remove password';

  @override
  String get securityTitle => 'Encrypt document';

  @override
  String get securityMessage =>
      'The saved file can\'t be opened without this password. If you forget it, the file can\'t be recovered.';

  @override
  String get securityPassword => 'Password';

  @override
  String get securityConfirm => 'Repeat password';

  @override
  String get securityMismatch => 'Passwords don\'t match';

  @override
  String get securityTooShort => 'Enter at least 4 characters';

  @override
  String get securitySet => 'Password set. It will be applied when you save.';

  @override
  String get securityRemoved =>
      'Password removed. It will be applied when you save.';

  @override
  String get securityProtectedBadge => 'Encrypted (AES-256)';

  @override
  String get actionApply => 'Apply';

  @override
  String get compressTitle => 'Compress PDF';

  @override
  String get compressHigh => 'High quality';

  @override
  String get compressHighHint => 'Small reduction; images look almost the same';

  @override
  String get compressBalanced => 'Balanced (recommended)';

  @override
  String get compressBalancedHint => 'Looks good on screen and in print';

  @override
  String get compressSmall => 'Smallest file';

  @override
  String get compressSmallHint =>
      'For email and messaging; image quality drops noticeably';

  @override
  String get compressAction => 'Compress';

  @override
  String get compressing => 'Compressing…';

  @override
  String compressResult(String before, String after, int percent) {
    return '$before → $after ($percent% smaller)';
  }

  @override
  String get compressNoGain =>
      'The file is already well compressed; it couldn\'t be made smaller.';

  @override
  String get compressSaveAs => 'Save compressed copy';

  @override
  String get exportImages => 'Save as images';

  @override
  String get exportImagesTitle => 'Save pages as images';

  @override
  String get exportPages => 'Pages';

  @override
  String exportAllPages(int count) {
    return 'All pages ($count)';
  }

  @override
  String exportCurrentPage(int page) {
    return 'Current page ($page)';
  }

  @override
  String get exportFormat => 'Format';

  @override
  String get exportResolution => 'Resolution';

  @override
  String get exportDpiScreen => 'Screen';

  @override
  String get exportDpiStandard => 'Standard';

  @override
  String get exportDpiHigh => 'High';

  @override
  String exportProgress(int done, int total) {
    return 'Preparing page $done/$total…';
  }

  @override
  String exportImagesDone(int count) {
    return '$count images saved';
  }

  @override
  String get exportImagesFailed => 'Couldn\'t save the images';

  @override
  String get homeTools => 'Tools';

  @override
  String get homeImagesToPdf => 'Images to PDF';

  @override
  String get homeImagesToPdfHint => 'Combine photos into one PDF';

  @override
  String get homeScan => 'Scan document';

  @override
  String get homeScanHint => 'Turn paper into a PDF with your camera';

  @override
  String get convertTitle => 'Images to PDF';

  @override
  String get convertAddImages => 'Add images';

  @override
  String get convertAddScan => 'Scan';

  @override
  String get convertCreate => 'Create PDF';

  @override
  String get convertEmpty => 'Add images or scan a document to start.';

  @override
  String get convertPageSize => 'Page size';

  @override
  String get convertFitImage => 'Fit image';

  @override
  String get convertMargin => 'Margin';

  @override
  String get convertMarginNone => 'None';

  @override
  String get convertMarginSmall => 'Narrow';

  @override
  String get convertMarginNormal => 'Normal';

  @override
  String get convertCreating => 'Creating PDF…';

  @override
  String get convertEdit => 'Crop and enhance';

  @override
  String get convertRemove => 'Remove';

  @override
  String get convertFailed => 'Couldn\'t create the PDF';

  @override
  String get convertImageFailed => 'Some images couldn\'t be opened';

  @override
  String get convertDiscardTitle => 'Discard pages?';

  @override
  String get convertDiscardMessage => 'The images you added will be lost.';

  @override
  String get convertDiscard => 'Discard';

  @override
  String get untitledScan => 'Scanned document';

  @override
  String get untitledImages => 'Images to PDF';

  @override
  String get scanFilterOriginal => 'Original';

  @override
  String get scanFilterEnhanced => 'Document';

  @override
  String get scanFilterGrayscale => 'Grayscale';

  @override
  String get scanFilterBlackWhite => 'Black & white';

  @override
  String get scanRotate => 'Rotate';

  @override
  String get scanFullImage => 'Whole image';

  @override
  String get scanAutoDetect => 'Detect edges';

  @override
  String get scanNotDetected =>
      'Couldn\'t find the page edges; drag the corners.';

  @override
  String get scanNoCamera => 'Couldn\'t open the camera';

  @override
  String get securityTooLong => 'Password is too long (at most 127 bytes)';

  @override
  String fileTooLargeToSave(String size) {
    return 'The file is too large to save on this device at once ($size). Choose fewer pages or a lower resolution.';
  }

  @override
  String compressResultSize(String size) {
    return 'Compressed document: $size';
  }

  @override
  String get saveSourceChanged =>
      'The file was changed by another app while open. It was not saved, to avoid writing a corrupted file; close and reopen the document.';

  @override
  String get ocrAction => 'Recognize text (OCR)';

  @override
  String get ocrTitle => 'Recognize text';

  @override
  String get ocrHint =>
      'Text on scanned pages is read on your device; after saving, the document can be searched and copied.';

  @override
  String get ocrPagesWithoutText => 'Pages without text';

  @override
  String ocrCurrentPage(int page) {
    return 'Current page ($page)';
  }

  @override
  String ocrAllPages(int count) {
    return 'All pages ($count)';
  }

  @override
  String get ocrRun => 'Recognize';

  @override
  String get ocrPreparing => 'Checking pages…';

  @override
  String ocrProgress(int done, int total) {
    return 'Reading page $done/$total…';
  }

  @override
  String ocrDone(int pages, int lines) {
    return 'Recognized $lines lines on $pages pages. It becomes searchable when you save.';
  }

  @override
  String get ocrNothing => 'No text was found.';

  @override
  String get ocrAllHaveText => 'All pages already have selectable text.';

  @override
  String get ocrFailed => 'Couldn\'t recognize text';

  @override
  String get ocrShowText => 'Show text';

  @override
  String get ocrTextTitle => 'Document text';

  @override
  String ocrPageHeader(int page) {
    return '— Page $page —';
  }

  @override
  String get ocrCopy => 'Copy all';

  @override
  String get ocrCopied => 'Text copied to clipboard';

  @override
  String get convertOcr => 'Recognize text (searchable PDF)';

  @override
  String get documentTextAction => 'Show and copy text';

  @override
  String get documentTextLoading => 'Preparing text…';

  @override
  String get documentTextEmpty =>
      'The document has no selectable text. Use “Recognize text (OCR)” to read it.';

  @override
  String get documentTextTruncated =>
      'Showing the beginning of the text; “Copy all” copies everything.';

  @override
  String get ocrAllPagesHint =>
      'Text that is already selectable is not added twice';

  @override
  String get toolEditText => 'Edit text';

  @override
  String get toolHintEditText => 'Tap the line you want to edit';

  @override
  String get editTextLoading => 'Reading the page text…';

  @override
  String get editTextNoText =>
      'This page has no editable text. For scanned pages use “Recognize text (OCR)”.';

  @override
  String get editTextNoLine => 'There is no editable line here';

  @override
  String get editTextDialogTitle => 'Edit line';

  @override
  String get editTextHint => 'Enter: apply · Esc: cancel';

  @override
  String saveTextEditUnsupported(int page) {
    return 'The text on page $page can\'t be changed safely because of how this PDF is built. Nothing was saved, to avoid damaging the page; undo the text edit on that page and save again.';
  }

  @override
  String get saveTextEditGlyph =>
      'Some characters in the edited text (such as symbols or emoji) are not in the embedded font. Remove them and save again.';

  @override
  String get saveTextEditMismatch =>
      'The edited text was not found in the file (it may have changed outside the app). Reopen the document and try again.';

  @override
  String editTextUnsupported(String characters) {
    return 'These characters are not in the font and were not added: $characters';
  }

  @override
  String get editTextRestore => 'Restore original text';
}
