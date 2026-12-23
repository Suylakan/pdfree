# flutter_onnxruntime 1.10.0 — PDFree kopyası

Kaynak: pub.dev, `flutter_onnxruntime` 1.10.0 (MIT, bkz. `LICENSE`).

**Neden kopya?** Özgün paket iPhone ve Mac için ONNX Runtime'ı eklenti yazarının GitHub deposundan
indirir. PDFree yalnızca Microsoft'un yayımladığı dosyaları kullanır.

**Özgün paketten farklar**

- `ios/flutter_onnxruntime/Package.swift` ve `macos/flutter_onnxruntime/Package.swift`: uzak paket yok;
  yerel `onnxruntime-1.28.0/` klasörü kullanılır (git'e eklenmez, `tool/fetch_onnxruntime.py ios macos` üretir).
- `*.podspec` silindi: CocoaPods yolu başka bir ikili dosya getirirdi.
- `example/`, `doc/`, `CONTRIBUTING.md` ve paket resmi alınmadı.

Diğer dosyalar değiştirilmedi. `test/tool/apple_onnxruntime_test.dart` bu kuralları denetler.

**Sürüm yükseltirken:** klasör adı, `Package.swift` içindeki `ort`, `tool/fetch_onnxruntime.py` içindeki
`VERSION`, `tool/onnxruntime.sha256` ve `third_party/onnxruntime_objectivec-*` birlikte değişmelidir.
ONNX Runtime 1.29 ve sonrası telemetriyi varsayılan olarak AÇIK getirir: kapatmadan yükseltmeyin.
