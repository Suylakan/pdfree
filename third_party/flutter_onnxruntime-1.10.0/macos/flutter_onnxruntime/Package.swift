// swift-tools-version: 5.9
import PackageDescription

// PDFree: bu dosya pub.dev'deki flutter_onnxruntime 1.10.0'dan farklıdır (bkz. ../../PDFREE.md).
// Özgün dosya ONNX Runtime'ı eklenti yazarının GitHub deposundan indirir. Burada uzak bağımlılık
// YOKTUR: kitaplık ve köprü kaynağı tool/fetch_onnxruntime.py ile Microsoft'un resmî NuGet
// paketinden ve kaynağından hazırlanır. Klasör yoksa derleme durur; başka yere başvurulmaz.
// Sürüm klasör adındadır: eski sürümden kalan klasör yeni sürümle karışmaz.
let ort = "onnxruntime-1.28.0"

let package = Package(
  name: "flutter_onnxruntime",
  platforms: [
    .macOS("14.0")
  ],
  products: [
    // Flutter araçları ürün adını eklenti adının tireli hâli olarak bekler.
    .library(name: "flutter-onnxruntime", targets: ["flutter_onnxruntime"])
  ],
  targets: [
    .target(
      name: "flutter_onnxruntime",
      dependencies: ["flutter_onnxruntime_objc", "OnnxRuntimeBindings"],
      resources: [
        .process("PrivacyInfo.xcprivacy")
      ]
    ),
    // SwiftPM karışık dilli hedefi desteklemez: C++ köprüsü ayrı modüldedir (özgün dosyadaki gibi).
    .target(
      name: "flutter_onnxruntime_objc",
      dependencies: ["OnnxRuntimeBindings", "onnxruntime"],
      cxxSettings: [
        // Başlıklar "onnxruntime/..." önekiyle bulunur.
        .define("SPM_BUILD"),
        .headerSearchPath("vendor")
      ]
    ),
    // microsoft/onnxruntime v1.28.0, objectivec/ (eğitim dosyaları hariç)
    .target(
      name: "OnnxRuntimeBindings",
      dependencies: ["onnxruntime"],
      path: "\(ort)/objectivec",
      cxxSettings: [
        .define("SPM_BUILD")
      ],
      linkerSettings: [
        .linkedLibrary("c++"),
        .linkedFramework("CoreML"),
        .linkedFramework("Foundation")
      ]
    ),
    // Dinamik kitaplık (libonnxruntime.1.dylib, yalnızca Apple silicon): Xcode pakete koyup imzalar.
    .binaryTarget(name: "onnxruntime", path: "\(ort)/onnxruntime.xcframework")
  ],
  cxxLanguageStandard: .cxx17
)
