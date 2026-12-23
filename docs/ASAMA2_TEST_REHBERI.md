# Aşama 2 — Özellikler ve test rehberi

Uygulamayı çalıştırmak için:

```powershell
cd C:\dev\pdfree
python tool\fetch_onnxruntime.py   # yalnızca ilk kurulumda
flutter run -d windows
```

Otomatik testler:

```powershell
flutter test                                                  # birim + gerçek PDFium testleri
flutter test integration_test\app_flow_test.dart -d windows   # gerçek pencerede uçtan uca senaryolar
```

---

## Yeni kaydetme altyapısı (tüm özelliklerin temeli)

**Ne değişti:** Kaydederken artık belge, açtığınız dosyanın kendisi üzerine kurulur. Böylece
**yer imleri (içindekiler), form alanları, belge bilgileri ve bağlantılar korunur.** Aşama 1'de
bunlar kaydedince kayboluyordu.

- Dosya diskten, ekrandaki kopyadan bağımsız olarak yeniden açılır; düzenlemeler (sayfa
  sırası, silme, döndürme, işaretlemeler, form değerleri) PDFium'un arka plan iş parçacığında
  uygulanır. Arayüz donmaz.
- **Silinen sayfalar dosyadan gerçekten çıkar.** PDFium sayfayı listeden kaldırır ama içeriğini
  dosyada bırakır; PDFree'nin kendi temizleyicisi bu artıkları siler: metin, resimler,
  yalnızca o sayfada kullanılan fontlar (tüm sayfaların ortak kaynak sözlüğü kullandığı
  FPDF/TCPDF tarzı dosyalarda da), yer imleri, form alanları, erişilebilirlik etiketleri
  (/Alt metinleri) ve eski form değerleri. Paylaştığınız dosyada sildiğiniz sayfa geri getirilemez.
  Emin olunamayan durumda (çözülemeyen içerik) temizleyici dokunmaz: dosya asla bozulmaz.
  Renk uzaylarına (PDF/A'daki DefaultRGB / DefaultCMYK dahil) hiç dokunulmaz.
- Belge açıkken dosya başka bir uygulama tarafından değiştirilirse, karışık / bozuk dosya
  yazmak yerine kaydetme durur ve belgeyi yeniden açmanız istenir.
- Her kayıt, yazıldıktan sonra yeniden açılıp sayfa sayısı doğrulanır; bozuk dosya asla
  orijinalin yerine geçmez.
- Dosya açıldıktan sonra başka bir uygulama tarafından değiştirildiyse, ekrandaki sürüm esas
  alınır (bellekteki kopyadan kaydedilir).

## 8. Form doldurma

**Ne yapıldı:** Doldurulabilir PDF formları (AcroForm) açılınca üstte bir bilgi şeridi çıkar
ve alanlar hafifçe vurgulanır (şeritten ya da ⋮ menüsünden kapatılabilir).
- **Metin alanı:** dokunun ve yazın. **Enter** bitirir (çok satırlı alanda yeni satır),
  **Tab** bitirir, **Esc** vazgeçer. Yazarken Ctrl+Z metindeki son değişikliği geri alır.
- **Onay kutusu / radyo düğmesi:** dokunun, anında değişir.
- **Açılır liste / liste:** dokunun, seçenek seçin.
- **İmza alanı:** dokunun → imza çizin ya da kayıtlı imzayı seçin → imza alana sığdırılır.
- Her değişiklik geri alınabilir (**Ctrl+Z / Ctrl+Y**). Kaydedince değerler PDF'in **kendi
  form alanlarına** yazılır (görünümleri PDFium üretir): dosya Acrobat'ta da doldurulmuş
  görünür ve hâlâ düzenlenebilir. Birden çok sayfada tekrarlanan alan (ör. her sayfanın
  başındaki "Ad Soyad") her sayfada güncellenir.
- Yazarken sayfayı kaydırabilir / yakınlaştırabilirsiniz, alan açık kalır; Boşluk ve oklar
  alana gider. Alanın karakter sınırı (/MaxLen) yazarken de uygulanır.
- Karma (AcroForm + XFA) devlet / vergi formları da doldurulur; kaydederken eski XFA verisi atılır.

**Nasıl test edilir:** Bir başvuru formu açın, birkaç alan doldurun, kutu işaretleyin,
kaydedin; dosyayı Edge/Acrobat'ta açıp değerleri ve alanların hâlâ düzenlenebildiğini görün.
Sonra PDFree'de yeniden açın: değerler formdan okunur.

**Sınırlar:** Yalnızca ana belgenin alanları doldurulur (birleştirilen ikinci bir PDF'in
alanları görünür ama değiştirilemez). Saf XFA formları, çoklu seçimli listeler ve
hesaplama/biçimlendirme betikleri (JavaScript) desteklenmez.

## 12. Şifre ekleme / kaldırma

**Ne yapıldı:** ⋮ menüsü → **Şifre ile koru**: şifreyi iki kez girin (en az 4 karakter).
Kaydettiğinizde dosya **AES-256** ile şifrelenir (PDF 2.0 / Acrobat X ve sonrası ile uyumlu).
Başlıkta 🔒 simgesi görünür. **Şifreyi değiştir / kaldır** aynı menüdedir.
- Şifreli bir PDF açtıysanız, kaydettiğinizde **aynı şifreyle korunmaya devam eder**
  (Aşama 1'de şifresiz kaydediliyordu). Korumayı kaldırmak için "Şifreyi kaldır" deyip kaydedin.
- Şifre yalnızca bellekte tutulur; hiçbir yere yazılmaz.
- Belgeyi **sahip şifresiyle** açtıysanız, o şifre kaydedilen kopyanın açılış şifresi
  yapılmaz (asıl kullanıcı şifresini bilenler dışarıda kalmasın); kaydederken "şifresiz
  olacak" uyarısı çıkar, isterseniz yeni şifre koyarsınız.
- Şifreleme bir nedenle yapılamazsa dosya **hiç kaydedilmez** (asla sessizce şifresiz kaydedilmez).

**Nasıl test edilir:** Bir belgeye şifre koyup "Farklı kaydet" ile kaydedin; Edge/Acrobat'ta
açarken şifre sorulduğunu görün. PDFree'de açıp "Şifreyi kaldır" → kaydet → artık sorulmaz.

## 9. Sıkıştırma (kalite seviyeleriyle)

**Ne yapıldı:** ⋮ menüsü → **PDF'i sıkıştır…** Üç seviye:

| Seviye | Resimlerin en uzun kenarı | JPEG kalitesi | Ne zaman |
|---|---|---|---|
| Yüksek kalite | 2400 px | 85 | Baskı; kayıpsız resimler JPEG'e çevrilmez |
| Dengeli (önerilen) | 1600 px | 72 | Ekran ve normal baskı |
| En küçük dosya | 1100 px | 55 | E-posta / mesaj |

Ayrıca her seviyede: sıkıştırılmamış akışlar kayıpsız sıkıştırılır, kullanılmayan nesneler
atılır. Sonuç "12,4 MB → 3,1 MB (%75 küçüldü)" gibi gösterilir; **"Sıkıştırılmış kopyayı kaydet"**
ile ayrı bir dosyaya yazılır (açık belge ve orijinal dosya değişmez). Dosya zaten küçükse
bunu söyler ve yeni dosya önermez. Saydamlık maskeleri, CMYK / paletli / özel renk uzaylı
resimler bozulmasın diye dokunulmadan bırakılır.

**Nasıl test edilir:** Telefonla çekilmiş fotoğraflardan oluşan büyük bir PDF açın →
Dengeli → boyut farkını görün → kaydedip başka okuyucuda açın.

## 10. Resimlerden PDF ve kamerayla belge tarama

**Ne yapıldı:** Ana ekranda **Araçlar** bölümü:
- **Resimlerden PDF** (tüm platformlar): resim ekleyin (masaüstünde pencereye sürükleyip
  bırakabilirsiniz), sürükleyerek sıralayın, döndürün, silin. Sayfa boyutu A4 / Letter /
  Resme uy, kenar boşluğu Yok / Dar / Normal. Yatay resimler yatay sayfaya konur.
- **Belge tara** (Android / iOS): sistem kamerasıyla çekin → kâğıdın kenarları **otomatik
  bulunur** → köşeleri sürükleyerek düzeltin → filtre seçin (**Orijinal / Belge / Gri /
  Siyah-beyaz**) → "+" ile hemen sonraki sayfayı çekin. Tüm görüntü işleme arka planda ve
  cihazda yapılır (Google ML Kit gibi veri gönderen bileşen kullanılmaz; kamera izni bile
  istenmez, sistem kamera uygulaması kullanılır).
- Her resme dokunarak sonradan da **Kırp ve düzelt** yapılabilir.
- **PDF oluştur** → belge "Taranan belge 2026-12-08 14.30.pdf" adıyla düzenleyicide açılır;
  işaretleme, imza vb. eklenebilir. "Kaydet" yeri sorar. Kaydetmeden kapatırsanız
  uyarılırsınız; geçici dosyalar silinir.
- JPEG fotoğraflar yeniden sıkıştırılmadan (kalite kaybı olmadan) gömülür; telefonun yan
  çektiği fotoğraflar doğru yönde yerleşir. **Konum (GPS), cihaz bilgisi gibi üst veriler
  PDF'e konmaz.** iPhone (HEIC) fotoğrafları JPEG'e çevrilir; kırpma ekranında da açılır.
- Kamera çekimleri uygulamanın özel geçici klasöründe tutulur; uygulama beklenmedik
  kapanırsa bir sonraki açılışta silinir.

**Nasıl test edilir:** Masaüstünde 3–4 fotoğraf sürükleyip bırakın, birini döndürün, birini
kırpın, "PDF oluştur" → düzenleyicide kontrol edip kaydedin. Telefonda "Belge tara" ile bir
sayfayı masaya koyup çekin; kenarların bulunduğunu ve "Belge" filtresinin gölgeyi temizlediğini görün.

## 11. Sayfaları resim olarak kaydetme

**Ne yapıldı:** ⋮ menüsü → **Resim olarak kaydet…** Tüm sayfalar ya da geçerli sayfa,
PNG ya da JPEG, 72 / 150 / 300 dpi. İşaretlemeler, metinler, imzalar ve doldurulmuş form
değerleri resimde görünür (kaydedilecek PDF ile birebir aynı). Masaüstünde birden çok sayfa
seçtiğiniz klasöre `belge-001.png`… olarak yazılır (var olan dosyaların üzerine asla yazılmaz);
telefonda tek sayfa resim, çok sayfa ZIP olarak kaydedilir. Uzun işlemler iptal edilebilir.

**Nasıl test edilir:** Birkaç işaretleme ekleyin → 300 dpi PNG olarak tüm sayfaları bir
klasöre kaydedin → resimleri açıp işaretlemelerin göründüğünü kontrol edin.

## Doğrulama

- `flutter test`: 282 test (gerçek PDFium ile kaydetme, form doldurma, AES-256 şifreleme,
  silinen sayfa/eski form değeri artığı kalmaması, sıkıştırma, resimden PDF, tarama işleme).
- `integration_test/app_flow_test.dart` (Windows, gerçek pencere): Aşama 1 senaryosu,
  formu arayüzden doldurup kaydetme ve resimlerden PDF oluşturma.
- Android release APK derleniyor; birleştirilmiş manifestte **INTERNET izni yok**.

## Bilinen sınırlar

- macOS, iOS ve Linux bu makinede derlenmedi.
- Kamerayla tarama yalnızca Android / iOS'ta; masaüstünde "Resimlerden PDF" kullanılır.
- Kenar bulma tek eşikli bir yöntemdir: kâğıt arka plandan koyuysa ya da çok güçlü gölge
  varsa köşeler elle ayarlanır.
- Şifre korumasında izin kısıtlamaları (yazdırma / kopyalama yasağı) henüz yok; sahip
  şifresi açılış şifresiyle aynıdır. Şifre en fazla 127 bayttır (PDF 2.0 sınırı; Türkçe
  harfler 2 bayt sayılır); görünmez karakterler ve özel boşluklar Acrobat'taki gibi
  normalleştirilir (Unicode uyumluluk ayrıştırması — NFKC — yapılmaz).
- iOS'ta sistem kaydetme penceresi dosyayı belleğe alır: 300 MB üstü çıktılar (ör. 300 dpi'de
  yüzlerce sayfanın resmi) kaydedilmez, daha az sayfa / düşük çözünürlük önerilir.
- Yarıda kalan işlerin geçici klasörleri bir sonraki açılışta (2 saatten eskiyse) silinir.
- Formlarda JavaScript hesaplamaları ve XFA formları desteklenmez.

