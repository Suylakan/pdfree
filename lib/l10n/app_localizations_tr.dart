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

  @override
  String get formBanner =>
      'Bu belgede doldurulabilir form alanları var. Doldurmak için alanlara dokunun.';

  @override
  String get formHighlight => 'Alanları vurgula';

  @override
  String get menuMore => 'Diğer işlemler';

  @override
  String get securityProtect => 'Şifre ile koru';

  @override
  String get securityChange => 'Şifreyi değiştir';

  @override
  String get securityRemove => 'Şifreyi kaldır';

  @override
  String get securityTitle => 'Belgeyi şifrele';

  @override
  String get securityMessage =>
      'Kaydedilen dosya bu şifre olmadan açılamaz. Şifreyi unutursanız dosya kurtarılamaz.';

  @override
  String get securityPassword => 'Şifre';

  @override
  String get securityConfirm => 'Şifreyi tekrarla';

  @override
  String get securityMismatch => 'Şifreler aynı değil';

  @override
  String get securityTooShort => 'En az 4 karakter girin';

  @override
  String get securitySet => 'Şifre ayarlandı. Kaydettiğinizde uygulanacak.';

  @override
  String get securityRemoved =>
      'Şifre kaldırıldı. Kaydettiğinizde uygulanacak.';

  @override
  String get securityProtectedBadge => 'Şifreli (AES-256)';

  @override
  String get actionApply => 'Uygula';

  @override
  String get compressTitle => 'PDF\'i sıkıştır';

  @override
  String get compressHigh => 'Yüksek kalite';

  @override
  String get compressHighHint => 'Az küçültür; görüntüler neredeyse aynı kalır';

  @override
  String get compressBalanced => 'Dengeli (önerilen)';

  @override
  String get compressBalancedHint => 'Ekranda ve baskıda iyi görünür';

  @override
  String get compressSmall => 'En küçük dosya';

  @override
  String get compressSmallHint =>
      'E-posta ve mesaj için; görüntü kalitesi belirgin düşer';

  @override
  String get compressAction => 'Sıkıştır';

  @override
  String get compressing => 'Sıkıştırılıyor…';

  @override
  String compressResult(String before, String after, int percent) {
    return '$before → $after (%$percent küçüldü)';
  }

  @override
  String get compressNoGain =>
      'Dosya zaten iyi sıkıştırılmış; daha fazla küçültülemedi.';

  @override
  String get compressSaveAs => 'Sıkıştırılmış kopyayı kaydet';

  @override
  String get exportImages => 'Resim olarak kaydet';

  @override
  String get exportImagesTitle => 'Sayfaları resim olarak kaydet';

  @override
  String get exportPages => 'Sayfalar';

  @override
  String exportAllPages(int count) {
    return 'Tüm sayfalar ($count)';
  }

  @override
  String exportCurrentPage(int page) {
    return 'Geçerli sayfa ($page)';
  }

  @override
  String get exportFormat => 'Biçim';

  @override
  String get exportResolution => 'Çözünürlük';

  @override
  String get exportDpiScreen => 'Ekran';

  @override
  String get exportDpiStandard => 'Standart';

  @override
  String get exportDpiHigh => 'Yüksek';

  @override
  String exportProgress(int done, int total) {
    return 'Sayfa $done/$total hazırlanıyor…';
  }

  @override
  String exportImagesDone(int count) {
    return '$count resim kaydedildi';
  }

  @override
  String get exportImagesFailed => 'Resimler kaydedilemedi';

  @override
  String get homeTools => 'Araçlar';

  @override
  String get homeImagesToPdf => 'Resimlerden PDF';

  @override
  String get homeImagesToPdfHint => 'Fotoğrafları tek bir PDF\'te birleştirin';

  @override
  String get homeScan => 'Belge tara';

  @override
  String get homeScanHint => 'Kamerayla kâğıt belgeyi PDF\'e çevirin';

  @override
  String get convertTitle => 'Resimlerden PDF';

  @override
  String get convertAddImages => 'Resim ekle';

  @override
  String get convertAddScan => 'Tara';

  @override
  String get convertCreate => 'PDF oluştur';

  @override
  String get convertEmpty => 'Başlamak için resim ekleyin ya da belge tarayın.';

  @override
  String get convertPageSize => 'Sayfa boyutu';

  @override
  String get convertFitImage => 'Resme uy';

  @override
  String get convertMargin => 'Kenar boşluğu';

  @override
  String get convertMarginNone => 'Yok';

  @override
  String get convertMarginSmall => 'Dar';

  @override
  String get convertMarginNormal => 'Normal';

  @override
  String get convertCreating => 'PDF oluşturuluyor…';

  @override
  String get convertEdit => 'Kırp ve düzelt';

  @override
  String get convertRemove => 'Kaldır';

  @override
  String get convertFailed => 'PDF oluşturulamadı';

  @override
  String get convertImageFailed => 'Bazı resimler açılamadı';

  @override
  String get convertDiscardTitle => 'Sayfalar silinsin mi?';

  @override
  String get convertDiscardMessage => 'Eklediğiniz resimler kaybolacak.';

  @override
  String get convertDiscard => 'Sil';

  @override
  String get untitledScan => 'Taranan belge';

  @override
  String get untitledImages => 'Resimlerden PDF';

  @override
  String get scanFilterOriginal => 'Orijinal';

  @override
  String get scanFilterEnhanced => 'Belge';

  @override
  String get scanFilterGrayscale => 'Gri';

  @override
  String get scanFilterBlackWhite => 'Siyah-beyaz';

  @override
  String get scanRotate => 'Döndür';

  @override
  String get scanFullImage => 'Tüm resim';

  @override
  String get scanAutoDetect => 'Kenarları bul';

  @override
  String get scanNotDetected =>
      'Belge kenarları bulunamadı; köşeleri sürükleyin.';

  @override
  String get scanNoCamera => 'Kamera açılamadı';

  @override
  String get securityTooLong =>
      'Şifre çok uzun (en fazla 127 bayt; Türkçe harfler 2 sayılır)';

  @override
  String fileTooLargeToSave(String size) {
    return 'Dosya bu cihazda tek seferde kaydedilemeyecek kadar büyük ($size). Daha az sayfa ya da daha düşük çözünürlük seçin.';
  }

  @override
  String compressResultSize(String size) {
    return 'Sıkıştırılmış belge: $size';
  }

  @override
  String get saveSourceChanged =>
      'Dosya açıkken başka bir uygulama tarafından değiştirildi. Bozuk bir dosya oluşmaması için kaydedilmedi; belgeyi kapatıp yeniden açın.';

  @override
  String get ocrAction => 'Metni tanı (OCR)';

  @override
  String get ocrTitle => 'Metni tanı';

  @override
  String get ocrHint =>
      'Taranmış sayfalardaki yazılar cihazınızda okunur; kaydettiğinizde belge aranabilir ve kopyalanabilir olur.';

  @override
  String get ocrPagesWithoutText => 'Metni olmayan sayfalar';

  @override
  String ocrCurrentPage(int page) {
    return 'Geçerli sayfa ($page)';
  }

  @override
  String ocrAllPages(int count) {
    return 'Tüm sayfalar ($count)';
  }

  @override
  String get ocrRun => 'Tanı';

  @override
  String get ocrPreparing => 'Sayfalar inceleniyor…';

  @override
  String ocrProgress(int done, int total) {
    return 'Sayfa $done/$total okunuyor…';
  }

  @override
  String ocrDone(int pages, int lines) {
    return '$pages sayfada $lines satır tanındı. Kaydettiğinizde aranabilir olur.';
  }

  @override
  String get ocrNothing => 'Tanınacak metin bulunamadı.';

  @override
  String get ocrAllHaveText => 'Tüm sayfalarda zaten seçilebilir metin var.';

  @override
  String get ocrFailed => 'Metin tanınamadı';

  @override
  String get ocrShowText => 'Metni göster';

  @override
  String get ocrTextTitle => 'Belgenin metni';

  @override
  String ocrPageHeader(int page) {
    return '— Sayfa $page —';
  }

  @override
  String get ocrCopy => 'Tümünü kopyala';

  @override
  String get ocrCopied => 'Metin panoya kopyalandı';

  @override
  String get convertOcr => 'Metni tanı (aranabilir PDF)';

  @override
  String get documentTextAction => 'Metni göster ve kopyala';

  @override
  String get documentTextLoading => 'Metin hazırlanıyor…';

  @override
  String get documentTextEmpty =>
      'Belgede seçilebilir metin yok. “Metni tanı (OCR)” ile okutabilirsiniz.';

  @override
  String get documentTextTruncated =>
      'Metnin ilk kısmı gösteriliyor; “Tümünü kopyala” hepsini kopyalar.';

  @override
  String get ocrAllPagesHint =>
      'Zaten seçilebilir olan yazılar ikinci kez eklenmez';

  @override
  String get toolEditText => 'Metni düzenle';

  @override
  String get toolHintEditText => 'Düzenlemek istediğiniz satıra dokunun';

  @override
  String get editTextLoading => 'Sayfadaki metin okunuyor…';

  @override
  String get editTextNoText =>
      'Bu sayfada düzenlenebilir metin yok. Taranmış sayfalar için “Metni tanı (OCR)” kullanın.';

  @override
  String get editTextNoLine => 'Burada düzenlenebilir bir satır yok';

  @override
  String get editTextDialogTitle => 'Satırı düzenle';

  @override
  String get editTextHint => 'Enter: uygula · Esc: vazgeç';

  @override
  String saveTextEditUnsupported(int page) {
    return '$page. sayfadaki metin, bu PDF\'in yapısı nedeniyle güvenle değiştirilemiyor. Sayfa bozulmasın diye kaydedilmedi; o sayfadaki metin düzenlemesini geri alıp tekrar kaydedin.';
  }

  @override
  String get saveTextEditGlyph =>
      'Düzenlenen metindeki bazı karakterler (ör. simge, emoji) gömülü yazı tipinde yok. Bu karakterleri çıkarıp tekrar kaydedin.';

  @override
  String get saveTextEditMismatch =>
      'Düzenlenen metin dosyada bulunamadı (dosya dışarıda değişmiş olabilir). Belgeyi yeniden açıp tekrar deneyin.';

  @override
  String editTextUnsupported(String characters) {
    return 'Yazı tipinde bulunmayan karakterler eklenmedi: $characters';
  }

  @override
  String get editTextRestore => 'Özgün metne dön';
}
