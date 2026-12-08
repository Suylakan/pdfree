# Aşama 2 — Özellikler ve test rehberi

Uygulamayı çalıştırmak için:

```powershell
cd C:\dev\pdfree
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
  dosyada bırakır; PDFree'nin kendi temizleyicisi bu artıkları (metin, resim, eski form
  değerleri) siler. Paylaştığınız dosyada sildiğiniz sayfa geri getirilemez.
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
  görünür ve hâlâ düzenlenebilir.

**Nasıl test edilir:** Bir başvuru formu açın, birkaç alan doldurun, kutu işaretleyin,
kaydedin; dosyayı Edge/Acrobat'ta açıp değerleri ve alanların hâlâ düzenlenebildiğini görün.
Sonra PDFree'de yeniden açın: değerler formdan okunur.

**Sınırlar:** Yalnızca ana belgenin alanları doldurulur (birleştirilen ikinci bir PDF'in
alanları görünür ama değiştirilemez). XFA formları ve hesaplama/biçimlendirme betikleri
(JavaScript) desteklenmez.

## 12. Şifre ekleme / kaldırma

**Ne yapıldı:** ⋮ menüsü → **Şifre ile koru**: şifreyi iki kez girin (en az 4 karakter).
Kaydettiğinizde dosya **AES-256** ile şifrelenir (PDF 2.0 / Acrobat X ve sonrası ile uyumlu).
Başlıkta 🔒 simgesi görünür. **Şifreyi değiştir / kaldır** aynı menüdedir.
- Şifreli bir PDF açtıysanız, kaydettiğinizde **aynı şifreyle korunmaya devam eder**
  (Aşama 1'de şifresiz kaydediliyordu). Korumayı kaldırmak için "Şifreyi kaldır" deyip kaydedin.
- Şifre yalnızca bellekte tutulur; hiçbir yere yazılmaz.
- Şifreleme bir nedenle yapılamazsa dosya **hiç kaydedilmez** (asla sessizce şifresiz kaydedilmez).

**Nasıl test edilir:** Bir belgeye şifre koyup "Farklı kaydet" ile kaydedin; Edge/Acrobat'ta
açarken şifre sorulduğunu görün. PDFree'de açıp "Şifreyi kaldır" → kaydet → artık sorulmaz.

<!-- 9, 10, 11: sıkıştırma, resimlerden PDF + tarama, sayfaları resim olarak kaydetme — entegrasyondan sonra doldurulacak -->
