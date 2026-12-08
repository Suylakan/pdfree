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
| 2 | Form doldurma, sıkıştırma, resimden PDF, tarama, dışa aktarma, şifre | ⏳ |

Ayrıntılı özellik listesi ve test adımları: [docs/ASAMA1_TEST_REHBERI.md](docs/ASAMA1_TEST_REHBERI.md)

## Geliştirme

Gereksinimler: Flutter **3.50.2** (Dart 3.14.2). Windows'ta ayrıca Geliştirici Modu,
Visual Studio C++ araçları ve Windows SDK; Android için NDK.

> Windows'ta proje yolunda boşluk veya Türkçe karakter (ör. `Masaüstü`) ve OneDrive
> klasörü derleme sorunlarına yol açar. Projeyi `C:\dev\pdfree` gibi bir yerde tutun.

```powershell
flutter pub get
flutter run -d windows
flutter test
```

## Mimari

```
lib/
├── app/            # uygulama kabuğu: tema, yönlendirme, kısayollar
├── core/           # özelliklerden bağımsız altyapı
│   ├── pdf/        # ★ PDF işlemleri katmanı (PdfEngine arayüzü + pdfrx/PDFium uygulaması)
│   ├── files/      # dosya seçme, doğrulama, güvenli kaydetme
│   ├── history/    # geri al / yinele
│   └── storage/    # cihazda küçük kalıcı veriler
├── features/       # her özellik: presentation / application / domain / data
└── l10n/           # Türkçe (ana) ve İngilizce metinler
```

Düzenlemeler orijinal PDF'e anında yazılmaz: bellekte değişmez bir `EditSession`
(kaynak dosyalar + sayfa listesi + katmanlar) tutulur. Kaydederken yeni PDF, PDFium
arka plan iş parçacığında üretilir, geçici dosyaya yazılır ve atomik olarak yerine
taşınır. Orijinal dosyanın üzerine yazmadan önce her zaman onay istenir.

## Lisans

MIT. Üçüncü taraf lisansları (PDFium vb.) uygulama içindeki **Lisanslar** sayfasındadır.
