import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ocr_processing.dart';

/// Cihaz üzerinde OCR (PaddleOCR: PP-OCRv5 mobil algılama + PP-OCRv6 small tanıma, ONNX Runtime).
///
/// Hiçbir veri cihazdan çıkmaz. Modeller uygulamaya gömülüdür (assets/ocr/).
abstract interface class OcrEngine {
  /// [rgba] resmindeki metin satırlarını okuma sırasıyla döndürür (konumlar piksel).
  Future<List<OcrLine>> recognize(Uint8List rgba, int width, int height);

  Future<void> dispose();
}

class PaddleOcrEngine implements OcrEngine {
  PaddleOcrEngine({this.detLongSide = 1600, this.minConfidence = 0.5, this.recModelFile, this.dictFile});

  /// Değerlendirme / test için: gömülü model yerine diskteki tanıma modeli ve sözlüğü.
  final String? recModelFile;
  final String? dictFile;

  static const detModel = 'assets/ocr/ppocrv5_mobile_det.onnx';
  static const recModel = 'assets/ocr/ppocrv6_small_rec.onnx';
  static const dictAsset = 'assets/ocr/ppocrv6_small_dict.txt';

  /// Algılama girişinin uzun kenarı. Belge sayfasında küçük yazılar için 960'tan büyük.
  final int detLongSide;

  /// Bundan düşük güvenli satırlar atılır (PaddleOCR drop_score).
  final double minConfidence;

  OrtSession? _det;
  OrtSession? _rec;
  List<String>? _dict;
  Future<void>? _loading;

  Future<void> _ensureLoaded() => _loading ??= () async {
    final ort = OnnxRuntime();
    _det = await ort.createSessionFromAsset(detModel);
    _rec = recModelFile == null ? await ort.createSessionFromAsset(recModel) : await ort.createSession(recModelFile!);
    final text = dictFile == null ? await rootBundle.loadString(dictAsset) : await File(dictFile!).readAsString();
    _dict = text.split('\n').where((c) => c.isNotEmpty).toList();
  }();

  @override
  Future<List<OcrLine>> recognize(Uint8List rgba, int width, int height) async {
    await _ensureLoaded();
    final det = _det!;
    final rec = _rec!;
    final dict = _dict!;
    final longSide = detLongSide;

    // 1) Algılama: ön işlem arka planda, çıkarım ONNX Runtime'ın yerel iş parçacığında.
    final input = await _detInputInBackground(rgba, width, height, longSide);
    final detIn = await OrtValue.fromList(input.data, [1, 3, input.height, input.width]);
    final detOut = await det.run({det.inputNames.first: detIn});
    await detIn.dispose();
    final probValue = detOut.values.first;
    final probList = await probValue.asFlattenedList();
    for (final v in detOut.values) {
      await v.dispose();
    }
    final prob = probList is Float32List ? probList : Float32List.fromList(probList.cast<double>());
    final boxes = await _detectInBackground(prob, input.width, input.height, input.scaleX, input.scaleY);
    if (boxes.isEmpty) return const [];

    // 2) Satırları kırp (arka planda), benzer en-boy oranlarını birlikte tanı.
    final quads = [for (final b in boxes) b.points];
    final crops = await _cropInBackground(rgba, width, height, quads);
    final order = List<int>.generate(crops.length, (i) => i)
      ..sort((a, b) => (crops[a].width / crops[a].height).compareTo(crops[b].width / crops[b].height));
    final classes = dict.length + 2;
    final texts = List<({String text, double confidence})?>.filled(crops.length, null);
    for (final batch in planRecBatches([for (final i in order) crops[i]], classes: classes)) {
      final indices = [for (final k in batch) order[k]];
      final batchCrops = [for (final i in indices) crops[i]];
      final input = await _recBatchInBackground(batchCrops);
      final recIn = await OrtValue.fromList(input.data, [input.count, 3, kRecHeight, input.width]);
      final recOut = await rec.run({rec.inputNames.first: recIn});
      await recIn.dispose();
      final outValue = recOut.values.first;
      final shape = outValue.shape; // N × T × C
      final flat = await outValue.asFlattenedList();
      for (final v in recOut.values) {
        await v.dispose();
      }
      final probs = flat is Float32List ? flat : Float32List.fromList(flat.cast<double>());
      final decoded = ctcDecode(probs, shape[0], shape[1], shape[2], dict);
      for (var k = 0; k < indices.length; k++) {
        texts[indices[k]] = decoded[k];
      }
    }

    final kept = <int>[
      for (var i = 0; i < boxes.length; i++)
        if (texts[i] case final d? when d.text.isNotEmpty && d.confidence >= minConfidence) i,
    ];
    // Türkçe olup olmadığına sayfanın tamamına bakarak karar verilir.
    final turkish = looksTurkish([for (final i in kept) texts[i]!.text]);
    return [
      for (final i in kept)
        OcrLine(
          text: normalizeTurkishOcr(texts[i]!.text, turkish: turkish),
          confidence: texts[i]!.confidence,
          box: boxes[i].points,
        ),
    ];
  }

  @override
  Future<void> dispose() async {
    await _loading;
    await _det?.close();
    await _rec?.close();
    _det = null;
    _rec = null;
    _loading = null;
  }
}

// Arka plan işleri. Isolate'e giden kapanışlar yalnızca bu üst düzey fonksiyonlarda
// oluşturulur: bir metodun içinde oluşturulsalar motor nesnesini (gönderilemeyen
// Future alanıyla birlikte) yakalayabilir ve "object is unsendable" hatası verirler.

Future<DetInput> _detInputInBackground(Uint8List rgba, int width, int height, int longSide) =>
    Isolate.run(() => prepareDetInput(rgba, width, height, longSide: longSide));

Future<List<OcrBox>> _detectInBackground(Float32List prob, int w, int h, double scaleX, double scaleY) =>
    Isolate.run(() => detectBoxes(prob, w, h, scaleX: scaleX, scaleY: scaleY));

Future<List<LineCrop>> _cropInBackground(Uint8List rgba, int width, int height, List<List<OcrPoint>> quads) =>
    Isolate.run(() => [for (final q in quads) cropQuad(rgba, width, height, q)]);

Future<RecBatch> _recBatchInBackground(List<LineCrop> crops) => Isolate.run(() => prepareRecBatch(crops));

/// Uygulama boyunca tek OCR motoru (modeller ilk kullanımda yüklenir).
final ocrEngineProvider = Provider<OcrEngine>((ref) {
  final engine = PaddleOcrEngine();
  ref.onDispose(engine.dispose);
  return engine;
});
