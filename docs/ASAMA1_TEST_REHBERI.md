# Aşama 1 — Özellikler ve test rehberi

Uygulamayı çalıştırmak için:

```powershell
cd C:\dev\pdfree
python tool\fetch_onnxruntime.py   # yalnızca ilk kurulumda
flutter run -d windows
```

Otomatik testler:

```powershell
flutter test                                             # 64 birim testi (gerçek PDFium testleri dahil)
flutter test integration_test\app_flow_test.dart -d windows   # gerçek pencerede uçtan uca senaryo
```

---

## 1. PDF açma, görüntüleme, yakınlaştırma, küçük resimler

**Ne yapıldı:** Ana ekranda büyük "PDF Aç" butonu ve son açılan dosyalar. Masaüstünde
pencereye PDF sürükleyip bırakarak ya da **Ctrl+O** ile açma. Şifreli PDF'lerde şifre sorulur
(yanlışta tekrar sorar). Görüntüleyici sayfaları parça parça ve arka planda çizer; 100+
sayfada arayüz donmaz.

**Nasıl test edilir:**
1. "PDF Aç" ile bir PDF açın → sol panelde küçük resimler, sağ altta yakınlaştırma çubuğu.
2. **Ctrl + / Ctrl − / Ctrl+0** ile yakınlaştırın; sayfa göstergesine (ör. "3 / 120") tıklayıp sayfaya gidin.
3. Küçük resme tıklayın → o sayfaya gider; kaydırınca seçili küçük resim takip eder.
4. Pencereyi daraltın (< 600 px) → mobil düzen: altta araç çubuğu, sayfalar alttan açılan ızgarada.
5. Ana ekranda son açılanlar listesi; olmayan bir dosyaya tıklayınca "Listeden kaldır" önerisi.

## 2. Sayfa silme, döndürme, sürükle-bırak sıralama

**Ne yapıldı:** "Sayfaları düzenle" modu (üst çubukta 🗂 simgesi / mobilde alt çubuk).
Izgarada sayfa seçimi: tıklama, **Ctrl** ile çoklu, **Shift** ile aralık, **Ctrl+A** tümü.
Seçili sayfaları sola/sağa döndür, sil (**Del**). Sayfaları sürükleyip bırakarak sırala
(seçiliyse tüm seçim birlikte taşınır; mobilde uzun basıp sürükleyin). Değişiklikler anında
görünür, orijinal dosyaya kaydedene kadar dokunulmaz.

**Nasıl test edilir:** Birkaç sayfa seçip döndürün, silin, sürükleyip yerini değiştirin →
"Bitti" ile görüntüleyiciye dönün; değişiklikler görünür. **Ctrl+Z** her adımı geri alır.

## 3. Birleştirme ve seçili sayfaları ayrı dosya yapma

**Ne yapıldı:** Sayfa düzenleyicide "PDF ekle (birleştir)" seçimin arkasına (seçim yoksa
sona) başka bir PDF'in tüm sayfalarını ekler. Masaüstünde düzenleyiciye PDF sürüklemek de
ekler (birden fazla dosya sırayla). "Ayrı PDF olarak kaydet" seçili sayfaları — üzerlerindeki
işaretlemelerle birlikte — yeni bir dosyaya yazar. Sayfalar kayıpsız aktarılır (PDFium).

**Nasıl test edilir:** İki PDF birleştirip kaydedin; ayrıca birkaç sayfa seçip ayrı PDF yapın
ve başka bir okuyucuda (Edge, Acrobat) açın.

## 4. İşaretleme: vurgulama, altı çizme, üstü çizme, serbest çizim, not

**Ne yapıldı:** Araçlar üst çubukta (mobilde ✏️ ile açılan şerit). Vurgulama / altı çizme /
üstü çizme metnin üzerinden sürüklenince **metne yapışır** (satır satır); taranmış sayfada
sürüklenen alanı işaretler. Kalem serbest çizer. Not: sayfaya dokununca not yazdırır; not
simgesine dokunarak düzenlenir/silinir. Renk ve kalınlık sağ panelden (mobilde ⚙).
PDF'e **standart açıklama** (annotation) olarak yazılır → Acrobat/Edge'de de düzenlenebilir.

Kısayollar: **V** seç, **H** vurgula, **U** altını çiz, **K** üstünü çiz, **P** kalem, **N** not, **T** metin, **Esc** iptal.

## 5. Metin kutusu ve resim ekleme

**Ne yapıldı:** Metin aracıyla sayfaya dokunup yazın (boyut ve renk seçilebilir). Font
(Noto Sans) PDF'e gömülür → Türkçe karakterler (ğ, ş, ı, İ…) her okuyucuda doğru görünür;
ekranda gördüğünüz ile PDF birebir aynıdır. Resim: 🖼 ile seçin, sayfanın ortasına gelir.
Fotoğraflar (JPEG) **yeniden sıkıştırılmadan** gömülür (kalite kaybı yok, dosya şişmez).

**Seçme ve düzenleme:** "Seç" modunda içeriğe dokunun → mavi çerçeve; sürükleyerek taşıyın,
sağ alt tutamaçla boyutlandırın (resim/imzada oran korunur), ✕ ile ya da **Del** ile silin;
metinde ✎ ile içeriği düzenleyin.

## 6. İmza

**Ne yapıldı:** ✍ → kayıtlı imzalardan seçin ya da "Yeni imza" ile parmak/fare/kalemle çizin
("Sonra kullanmak için kaydet"). İmza vektör olarak saklanır ve PDF'e **vektör** olarak
yazılır: her boyutta keskin. Kayıtlı imzalar yalnızca cihazda tutulur (Android bulut yedeği kapalı).

## 7. Geri al / yinele

**Ne yapıldı:** Her işlem geri alınabilir (**Ctrl+Z**, **Ctrl+Y** / **Ctrl+Shift+Z**).
Sürükleyerek taşıma/boyutlandırma tek adım sayılır. Başlıkta • işareti kaydedilmemiş
değişiklik olduğunu gösterir; geri alarak kaydedilmiş hâle dönünce kaybolur.

## Kaydetme

- **Ctrl+S / Kaydet:** Masaüstünde **"Orijinal dosyanın üzerine yazılsın mı?"** onayı
  (Üzerine yaz / Kopya olarak kaydet / İptal). Şifreli belgede, kaydedilen dosyanın şifresiz
  olacağı açıkça uyarılır (şifre koyma Aşama 2'de).
- Yazma önce geçici dosyaya yapılır, başarılıysa atomik olarak yerine taşınır → yarıda kalan
  kayıt orijinali bozamaz. Dosya başka bir programda açıksa düzenlemeler kaybolmaz, uyarı verilir.
- **Ctrl+Shift+S / Farklı kaydet:** sistem penceresiyle yeni dosya. Mobilde "Kaydet" her zaman
  böyle çalışır (Android/iOS orijinal dosyaya doğrudan yazma izni vermez).
- Kaydedilmemiş değişiklik varken belgeyi kapatma, başka belge açma veya pencereyi kapatma
  "Değişiklikler kaydedilsin mi?" sorusunu gösterir.

## Güvenilirlik (bağımsız inceleme sonrası)

Kod, 4 farklı açıdan bağımsız olarak incelendi (kaydetme güvenliği, düzenleyici etkileşimi,
PDF geometrisi, platform/gizlilik); bulunan 27 sorundan 26'sı düzeltildi ve regresyon testleri eklendi:

- Kaydetme sırasında düzenleme ve ikinci kaydetme engellenir (veri kaybı yok).
- Üzerine yazma başarısız olursa (dosya başka programda açık) düzenlemeler ve geri alma geçmişi
  korunur; şifreli belgeler hafızadaki şifreyle yeniden açılır. Geri yüklenemezse çıktı
  `<ad> (kurtarılan).pdf` olarak yanına kaydedilir.
- Şifreli bir kaynak varsa her kaydetme yolunda "kaydedilen dosya şifresiz olacak" uyarısı.
- Sayfa üzerinde fare tekerleği, Ctrl+tekerlek yakınlaştırma, dokunmatik yüzey ve iki parmak her araçta çalışır.
- Telefon fotoğraflarının EXIF yönü dikkate alınır (yan dönmez).
- Windows'ta ayarlar, son dosyalar ve imzalar dolaşan (Roaming) değil yerel AppData'da tutulur.
- Android release APK'da **INTERNET izni yoktur** (derlemeyle doğrulandı).

## Bilinen sınırlar / sonraki adımlar

- Metin kutusu fontu tam gömülür (~430 KB). Alt küme (subset) gömme ile küçültülecek.
- İçeriği yan çizilmiş (ör. /Rotate ile yatay) sayfalarda altı/üstü çizme çizgisi metin yönüne göre değil sayfa yönüne göre çizilir.
- Farklı kaydet ile, o anda açık olan dosyanın kendisi seçilirse Windows kilidi nedeniyle kaydetme başarısız olur (uyarı verilir; "Kaydet" kullanın).
- iOS: kayıtlı imzalar iCloud yedeğinden henüz hariç tutulmuyor; macOS: son dosyalar uygulama yeniden açılınca güvenlik yer imi olmadan açılamayabilir. macOS/iOS/Linux bu makinede derlenemedi.
- Şifre koyma, sıkıştırma, form doldurma, resimden PDF, tarama, sayfayı resim olarak dışa aktarma: **Aşama 2**.
