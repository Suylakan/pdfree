# ONNX Runtime'ın yerel kodu (JNI) Java sınıflarını ADLARIYLA arar; R8 yeniden adlandırırsa
# ya da silerse OCR yalnızca yayın (release) derlemesinde çöker.
-keep class ai.onnxruntime.** { *; }
