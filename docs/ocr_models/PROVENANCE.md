# OCR modelleri — kaynak ve lisans

Uygulamaya gömülü (çalışırken hiçbir şey indirilmez). Lisans: Apache-2.0 (PaddleOCR / PaddlePaddle).

| Dosya (assets/ocr/) | Kaynak | Boyut | SHA-256 |
|---|---|---|---|
| ppocrv5_mobile_det.onnx | Hugging Face `PaddlePaddle/PP-OCRv5_mobile_det_onnx` → `inference.onnx` (resmî) | 4 826 518 | a431985659dc921974177a95adcfbb90fd9e51989a5e04d70d0b75f597b6e61d |
| ppocrv6_small_rec.onnx | ModelScope `RapidAI/RapidOCR` → `onnx/PP-OCRv6/rec/PP-OCRv6_rec_small.onnx` (PaddleOCR PP-OCRv6 çok dilli tanıma, ONNX; özet ModelScope'un yayımladığıyla aynı) | 21 234 383 | 6f327246b50388f3c176ae304bd95767ea6dc0c9ae92153ef8cbe210b3c14884 |
| ppocrv6_small_dict.txt | Tanıma modelinin KENDİ içine gömülü `character` üst verisi (18 708 karakter, Türkçe harfler dahil) | — | — |

Seçim (2026-12-15): Türkçe test metninde karakter hata oranı v5-latin %7,33, v6-tiny %6,28,
**v6-small %1,57** (21 satırın 17'si birebir). v5-latin "ı/İ" harflerini neredeyse hiç üretmiyordu.

Ön/son işlem ayarları bu klasördeki `det_inference.yml` ve `rec_inference.yml` dosyalarından alınmıştır
(algılama: uzun kenar 960, ImageNet normalizasyonu, DB eşik 0.3 / kutu 0.6 / genişletme 1.5;
tanıma: yükseklik 48, CTC çözme, sözlük + boşluk).
