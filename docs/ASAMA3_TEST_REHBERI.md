# Aşama 3 — Özellikler ve test rehberi

Uygulamayı çalıştırmak için (Windows'ta ONNX Runtime bir kez hazırlanır — Microsoft'un resmî
NuGet paketinden, SHA-256 özeti sabitlenmiş olarak):

```powershell
cd C:\dev\pdfree
python tool\fetch_onnxruntime.py
flutter run -d windows
```

Otomatik testler:

```powershell
flutter test                                                        # birim + gerçek PDFium testleri
flutter test integration_test\ocr_test.dart -d windows              # gerçek OCR modelleri (Türkçe)
flutter test integration_test\ocr_flow_test.dart -d windows         # metinsiz PDF → OCR → kaydet → aranabilir
flutter test integration_test\text_edit_flow_test.dart -d windows   # satıra dokun → yaz → kaydet
flutter test integration_test\app_flow_test.dart -d windows         # Aşama 1-2 senaryoları (+ resimlerden PDF'te otomatik OCR)
```

---

## 13. Metni tanıma (OCR) — taranmış belgeleri aranabilir yapma

**Ne yapıldı:** Taranmış ya da fotoğraftan oluşturulmuş sayfalardaki yazılar **cihazın
kendisinde** okunur (internet yok). Sonuç sayfaya **görünmez bir metin katmanı** olarak
eklenir: sayfa aynı görünür, ama kaydettikten sonra belgede **arama yapılabilir, metin
seçilip kopyalanabilir** (Acrobat'taki "aranabilir PDF" gibi).

- **⋮ → Metni tanı (OCR)…** → hangi sayfalar: **Metni olmayan sayfalar** (varsayılan; zaten
  seçilebilir metni olan sayfalar atlanır), **Geçerli sayfa** ya da **Tüm sayfalar**.
- İlerleme penceresinde "Sayfa 3/12 okunuyor…" görünür; **İptal** ile durdurulabilir
  (okunan sayfalar atılır, belge değişmez).
  Ağır işler (çizim, model çalıştırma, ön/son işlem) arka plan iş parçacıklarında çalışır.
- Bitince "N sayfada M satır tanındı" mesajı ve **Metni göster** düğmesi çıkar.
- Tanıma **tek adımda geri alınabilir** (Ctrl+Z). Aynı sayfayı yeniden tanımak eski katmanın
  yerini alır (çift metin oluşmaz).
- **Resimlerden PDF:** seçeneklerde **"Metni tanı (aranabilir PDF)"** varsayılan olarak
  açıktır; PDF oluşturulup düzenleyici açılınca metin otomatik tanınır.
- Modeller: PaddleOCR **PP-OCRv5** (satır bulma) + **PP-OCRv6 small** (çok dilli okuma,
  Türkçe ğ, ş, ı, İ dahil), uygulamaya gömülü (~26 MB). Kaynak ve özetler:
  [docs/ocr_models/PROVENANCE.md](ocr_models/PROVENANCE.md).

**Nasıl test edilir:** Bir belgeyi telefonla fotoğraflayın (ya da taranmış bir PDF açın) →
⋮ → Metni tanı → Tanı. Kaydedin, dosyayı Edge/Acrobat'ta açıp Ctrl+F ile bir kelime arayın;
metni seçip kopyalayın.

## 14. Belgenin metnini göster ve kopyala

**⋮ → Metni göster ve kopyala**: belgenin tüm metni sayfa başlıklarıyla bir pencerede
gösterilir (seçilebilir), **Tümünü kopyala** panoya alır. Henüz kaydedilmemiş OCR sonucu da
dahildir. Çok uzun belgelerde ilk 100 000 karakter gösterilir; kopyalama her zaman tamamını alır.

## 15. Metin düzenleme (gerçek satır düzenleme)

**Ne yapıldı:** PDF'teki **özgün metin** satır satır düzenlenir — üstüne beyaz kutu koyup
yeni yazı yazmak değil, metnin kendisi değişir.

- Araç çubuğunda **Metni düzenle** (kısayol **E**). Düzenlenebilir satırlar ince bir
  çerçeveyle gösterilir (düzenlenmiş olanlar farklı renkte).
- Satıra dokunun: satırın yerinde bir metin alanı açılır, imleç dokunduğunuz yere yakın
  durur. **Enter** ya da **Tab** uygular, **Esc** vazgeçer, alanın dışına dokunmak uygular.
  Yazdıklarınız **anında belgeye işlenir**: Enter'a basmadan kaydetmek, araç değiştirmek ya da
  belgeyi kapatmak yazılanı kaybettirmez (kapatırken "kaydedilsin mi?" sorulur). Düzenlenmiş
  bir satırda **⟲ (Özgün metne dön)** düğmesi değişikliği kaldırır. Dikey / eğik satırlar
  küçük bir pencerede düzenlenir.
- Her düzenleme **geri alınabilir** (Ctrl+Z / Ctrl+Y).
- **Kaydederken:** satırın yalnızca **değişen kısmı** PDF'in içerik akışından çıkarılır ve
  yeni metin tam onun yerine, **aynı konum, boyut, renk ve açıyla** yazılır; satırın geri
  kalanı özgün fontuyla kalır, sonraki kısım genişlik farkı kadar kayar. Örnek: "Normal **kalın**
  yazı" satırında yalnızca kalın kelimeyi değiştirirseniz kalınlık korunur.
- **Font:** yeni harflerin hepsi özgün fontta (sayfada) zaten kullanılmışsa **özgün font**
  kullanılır (ör. bir tutarı 1500 → 2750 yapmak); yoksa gömülü **Noto Sans** kullanılır
  (özgün kalın / italikse yapay kalın / italik verilir). Türkçe harfler her zaman doğru çıkar.
- Gömülü fontta olmayan karakterler (emoji, Çince vb.) alana alınmaz ve nedeni söylenir;
  böylece dosyaya boş kutu yazılmaz. Aynı denetim **metin kutusu** aracında da vardır.
- Sayfanın geri kalanı (çizimler, renkler, diğer yazılar) **bayt bayt aynı** kalır.
- Etiketli (erişilebilir) PDF'lerde yeni metin özgün metnin etiketini (MCID) taşır.
- Ekrandaki önizleme yaklaşıktır (Noto Sans ile çizilir); kaydedilen dosya yukarıdaki
  kurallarla üretilir.
- Belge açıkken dosya başka bir uygulamada değiştirildiyse ve düzenlenen satır bulunamazsa
  yanlış metni silmek yerine kaydetme durur ve belgeyi yeniden açmanız istenir.

**Nasıl test edilir:** Word'den PDF'e aktarılmış bir belge açın → **E** → bir tarihi ya da
tutarı değiştirin → Enter → Kaydet. Dosyayı başka bir görüntüleyicide açın: yeni metin aynı
yerde, aynı boyutta; eski metin aranınca bulunmuyor; metin seçilip kopyalanabiliyor.

## Doğrulama

- `flutter analyze`: sorun yok. `flutter test`: 407 test geçti, 1 test atlandı (içerik akışında yerinde
  düzenleme, CMYK / desen / satır içi resim içeren sayfaların piksel karşılaştırması, görünmez
  OCR katmanı, düzenleyicinin yazılanı kaybetmemesi, okuma sırası, Türkçe düzeltmesi).
- Windows, gerçek pencere: 10 senaryonun hepsi (OCR, metin düzenleme, form, çizim, resimden PDF):

```powershell
flutter test integration_test/all.dart -d windows
```

- Windows yayın derlemesi **temiz klasörden** yapıldı: ONNX Runtime uygulamanın yanına kuruluyor.
  Windows'ta ONNX Runtime'ın kullanım olayları (telemetri) açılışta kapatılır; çağrının başarılı
  döndüğü ayrıca denendi.
- Android yayın APK'sı: ONNX Runtime'ın yerel kodunun aradığı Java sınıflarının hepsi pakette
  duruyor, **INTERNET izni yok**. Dağıtım için mimari başına ayrı APK üretin (tek APK,
  kullanılmayan mimarilerin kitaplıklarını da taşır):

```powershell
flutter build apk --release --split-per-abi
```

## Bilinen sınırlar

**Metin düzenleme**
- Satır satır çalışır; paragraf yeniden akıtılmaz. Uzayan metin sağa doğru taşabilir.
- Başka bir içerik parçasının (form XObject) içindeki yazılar satır olarak sunulmaz;
  dokununca "Burada düzenlenebilir bir satır yok" denir.
- İçerik akışı güvenle çözümlenemeyen bir sayfa düzenlenmişse kaydetme **durur ve hangi
  sayfa olduğu söylenir**; dosya bozulmaz.
- Resim olarak taranmış yazı düzenlenemez; önce OCR ile yalnızca aranabilir yapılır.
- Özgün fontta bulunmayan bir harf yazılırsa değişen kısım Noto Sans ile yazılır; yazı tipi
  farkı görülebilir.

**OCR**
- El yazısı ve çok düşük çözünürlüklü taramalar güvenilir okunmaz.
- Büyük punto, tamamı büyük harfli başlıklarda **İ** bazen **I** okunur ("DILEKÇE").
- Yalnızca Noto Sans'ta olmayan karakterlerden oluşan satırlar (ör. tamamı Çince) bazı
  görüntüleyicilerde aranamayabilir.

**Platformlar**
- **Linux:** derleme dosyaları hazır (`python3 tool/fetch_onnxruntime.py linux`), bu makinede
  derleyici olmadığı için **derlenip denenmedi**.
- **macOS / iOS:** Mac olmadığı için **derlenmedi**. En düşük sürümler ONNX Runtime gereği
  macOS 14 ve iOS 16'dır. **Intel Mac desteklenmez:** Microsoft'un 1.28.0 için Intel dosyası yok.
- **Android:** yayın derlemesinin içeriği denetlendi, gerçek telefonda OCR **denenmedi**. Yayın APK'sı
  şimdilik hata ayıklama anahtarıyla imzalanır; mağazaya koymadan önce kendi anahtarınızı ekleyin.

**ONNX Runtime'ın kaynağı**
- Dört platformda da Microsoft'un yayımladığı dosyalar kullanılır. Windows, Linux, iPhone ve Mac:
  nuget.org'daki `Microsoft.ML.OnnxRuntime` 1.28.0 (SHA-256 özeti `tool/onnxruntime.sha256`).
  Android: Microsoft'un Maven paketi.
- Eklenti, iPhone ve Mac için kendi yazarının deposunu kullanıyordu. Microsoft'un Swift paketi
  deposu ve indirme sunucusu Kasım 2026'dan beri kapalı olduğundan eklentinin bir kopyası projeye
  alındı ve NuGet paketine bağlandı (`third_party/flutter_onnxruntime-1.10.0/PDFREE.md`).
- 1.28.0'da kalmak bilinçli bir karar: 1.29 ve sonrası Microsoft'a kullanım verisi gönderimini
  **varsayılan olarak açar**. Karşılığında 1.28.3'teki bellek güvenliği düzeltmeleri yok; uygulama
  yalnızca kendi içindeki modelleri yüklediği için risk düşük görünüyor.
- Aynı kural PDFium için geçerli **değildir**: pdfrx onu, özeti sabitlenmiş topluluk derlemelerinden
  alır (`bblanchon/pdfium-binaries`; iPhone ve Mac'te pdfrx yazarının `pdfium-xcframework` deposu).

**Mac, iPhone ve Linux'u sınamak**
`.github/workflows/build.yml` hazır ama **hiç çalıştırılmadı**: proje GitHub'a yüklenince her
platformda derler, OCR testini gerçek modellerle çalıştırır ve ONNX Runtime'ın kaynağını denetler.
Herkese açık depoda ücretsizdir; özel depoda Mac işleri yalnızca elle başlatılınca çalışır.
App Store'un kabulü ancak ücretli Apple geliştirici hesabıyla yüklenince anlaşılır.
