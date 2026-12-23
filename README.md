# PDFree

Ücretsiz, filigransız, tamamen cihaz üzerinde çalışan PDF düzenleyici.
Android, iOS, Windows, macOS ve Linux için tek kod tabanı (Flutter).

- **Abonelik yok, filigran yok.**
- **İnternet yok:** dosyalar hiçbir sunucuya gönderilmez; analitik veya takip kodu yoktur.
- **Hızlı:** PDFium motoru ayrı bir arka plan iş parçacığında çalışır; 100+ sayfalı belgelerde arayüz donmaz.

## Durum

| Aşama | Özellik | Durum |
|---|---|---|
| 1 | PDF açma, görüntüleme, yakınlaştırma, küçük resimler | ✅ |
| 1 | Sayfa silme, döndürme, sürükle-bırak sıralama | ✅ |
| 1 | Birleştirme, seçili sayfaları çıkarma | ✅ |
| 1 | Vurgulama, altı çizme, üstü çizme, serbest çizim, not | ✅ |
| 1 | Metin kutusu ve resim ekleme | ✅ |
| 1 | İmza (çiz, kaydet, tekrar kullan) | ✅ |
| 1 | Geri al / yinele | ✅ |
| 2 | Form doldurma (metin, kutu, radyo, liste, imza alanı) | ✅ |
| 2 | Sıkıştırma (3 kalite seviyesi) | ✅ |
| 2 | Resimlerden PDF ve kamerayla belge tarama (kenar bulma, filtreler) | ✅ |
| 2 | Sayfaları resim olarak kaydetme (PNG / JPEG, 72–300 dpi) | ✅ |
| 2 | Şifre ekleme / kaldırma (AES-256) | ✅ |
| 3 | Metin düzenleme (özgün satırı yerinde değiştirme) | ✅ |
| 3 | OCR: taranmış sayfaları aranabilir yapma (cihaz üzerinde, Türkçe) | ✅ |
| 3 | Belgenin metnini gösterme ve kopyalama | ✅ |

Ayrıntılı özellik listesi ve test adımları: [Aşama 1](docs/ASAMA1_TEST_REHBERI.md), [Aşama 2](docs/ASAMA2_TEST_REHBERI.md),
[Aşama 3](docs/ASAMA3_TEST_REHBERI.md)

## Geliştirme

Gereksinimler: Flutter **3.50.2** (Dart 3.14.2). Windows'ta ayrıca Geliştirici Modu,
Visual Studio C++ araçları ve Windows SDK; Android için NDK.

> Windows'ta proje yolunda boşluk veya Türkçe karakter (ör. `Masaüstü`) ve OneDrive
> klasörü derleme sorunlarına yol açar. Projeyi `C:\dev\pdfree` gibi bir yerde tutun.

```powershell
flutter pub get
python tool\fetch_onnxruntime.py   # bir kez: OCR için Microsoft'un resmî ONNX Runtime'ı
flutter run -d windows
flutter test
```

Mac ve Linux'ta:

```bash
flutter pub get
python3 tool/fetch_onnxruntime.py
flutter run -d macos    # Linux'ta: -d linux
```

Mac için Xcode ve macOS 14+; Linux için (Ubuntu adlarıyla) `clang cmake ninja-build pkg-config
libgtk-3-dev liblzma-dev` gerekir.

`fetch_onnxruntime.py` bulunduğunuz bilgisayarın platformunu hazırlar (Mac'te: iPhone ve Mac).
Android'de ek adım yoktur.

Mac, iPhone ve Linux sürümleri [`.github/workflows/build.yml`](.github/workflows/build.yml) ile
GitHub'da derlenip sınanabilir. Mac sürümü yalnızca Apple silicon (M1 ve sonrası) içindir:
Microsoft, ONNX Runtime'ı Intel Mac için artık yayımlamıyor.

## Mimari

```
lib/
├── app/            # uygulama kabuğu: tema, yönlendirme, kısayollar
├── core/           # özelliklerden bağımsız altyapı
│   ├── pdf/        # ★ PDF işlemleri katmanı (PdfEngine arayüzü + pdfrx/PDFium uygulaması)
│   ├── ocr/        # cihaz üzerinde metin tanıma (PaddleOCR modelleri + ONNX Runtime)
│   ├── files/      # dosya seçme, doğrulama, güvenli kaydetme
│   ├── history/    # geri al / yinele
│   └── storage/    # cihazda küçük kalıcı veriler
├── features/       # her özellik: presentation / application / domain / data
└── l10n/           # Türkçe (ana) ve İngilizce metinler
third_party/        # projeye alınan kaynaklar: flutter_onnxruntime kopyası ve Microsoft'un köprü kodu
```

Düzenlemeler orijinal PDF'e anında yazılmaz: bellekte değişmez bir `EditSession`
(kaynak dosyalar + sayfa listesi + katmanlar + form değerleri + şifre) tutulur.

Kaydetme üç adımdır:
1. **PDFium** (arka plan iş parçacığında) ana dosyayı diskten bağımsız olarak açar; form
   değerlerini yazar, sayfaları içe aktarır / siler / sıralar / döndürür, işaretlemeleri
   ekler. Yer imleri, form alanları ve belge bilgileri korunur.
2. **PDF temizleyici** (`lib/core/pdf/postprocess/`, saf Dart, ayrı isolate): silinen
   sayfaların ve eski form değerlerinin artıklarını atar, düzenlenen metni içerik akışında
   yerinde değiştirir (akışın geri kalanı bayt bayt aynı kalır), kayıpsız sıkıştırır, istenirse
   resimleri yeniden sıkıştırır ve AES-256 ile şifreler.
3. Sonuç yeniden açılıp doğrulanır, geçici dosyadan atomik olarak yerine taşınır.
   Orijinal dosyanın üzerine yazmadan önce her zaman onay istenir.

## Lisans

MIT. Üçüncü taraf lisansları (PDFium vb.) uygulama içindeki **Lisanslar** sayfasındadır.
