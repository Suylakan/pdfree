import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'ocr_processing.dart';

/// Kullanıcı OCR'dan vazgeçti.
class OcrCancelled implements Exception {
  const OcrCancelled();
}

/// Cihaz üzerinde OCR (PaddleOCR: PP-OCRv5 mobil algılama + PP-OCRv6 small tanıma, ONNX Runtime).
///
/// Hiçbir veri cihazdan çıkmaz. Modeller uygulamaya gömülüdür (assets/ocr/).
abstract interface class OcrEngine {
  /// [rgba] resmindeki metin satırlarını okuma sırasıyla döndürür (konumlar piksel).
  ///
  /// [shouldStop] adımlar arasında sorulur; `true` dönerse [OcrCancelled] atılır.
  Future<List<OcrLine>> recognize(Uint8List rgba, int width, int height, {bool Function()? shouldStop});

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

  /// Tek seferde istenen tanıma çıktısı. Android / iOS'ta veri platform kanalından birkaç
  /// kopyayla geçer; düşük bellekli telefonda taşmasın diye küçük tutulur.
  static final int _maxBatchBytes = Platform.isAndroid || Platform.isIOS ? 8 << 20 : 32 << 20;

  /// KleidiAI kapalı: SME'li yeni ARM işlemcilerde (Apple M4+, bazı yeni Android'ler) her iş
  /// parçacığı gördüğü en büyük satır için ayırdığı belleği geri vermiyor (onnxruntime#29538).
  /// Satır genişlikleri değişken olduğundan uzun belgelerde bellek şişerdi. Diğerlerinde etkisizdir.
  static final _sessionOptions = OrtSessionOptions(sessionConfigs: const {'mlas.disable_kleidiai': '1'});

  Future<void> _ensureLoaded() => _loading ??= _load();

  /// Başarısız yükleme saklanmaz (ör. disk doluydu): sonraki denemede baştan başlar.
  Future<void> _load() async {
    try {
      final ort = OnnxRuntime();
      _det = await ort.createSession(await _extractModel(detModel), options: _sessionOptions);
      _rec = await ort.createSession(recModelFile ?? await _extractModel(recModel), options: _sessionOptions);
      final text = dictFile == null ? await rootBundle.loadString(dictAsset) : await File(dictFile!).readAsString();
      _dict = text.split('\n').where((c) => c.isNotEmpty).toList();
    } catch (_) {
      _loading = null;
      await _closeSessions();
      rethrow;
    }
  }

  /// Modeli uygulamanın önbellek klasörüne çıkarır. Ad modelin boyunu da içerir: güncellenen
  /// model eskisinin yerine kullanılsın, yarım kalmış dosya yeniden yazılsın.
  static Future<String> _extractModel(String asset) async {
    final data = await rootBundle.load(asset);
    final dir = Directory(p.join((await getApplicationCacheDirectory()).path, 'ocr'));
    await dir.create(recursive: true);
    final file = File(p.join(dir.path, '${data.lengthInBytes}-${p.basename(asset)}'));
    if (!await file.exists() || await file.length() != data.lengthInBytes) {
      final part = File('${file.path}.part');
      await part.writeAsBytes(Uint8List.sublistView(data), flush: true);
      await part.rename(file.path);
    }
    return file.path;
  }

  Future<void> _closeSessions() async {
    final sessions = [_det, _rec];
    _det = null;
    _rec = null;
    _dict = null;
    for (final session in sessions) {
      try {
        await session?.close();
      } catch (_) {
        // Kapatılamayan oturum yeni yüklemeyi engellemesin.
      }
    }
  }

  /// Modeli çalıştırır; ilk çıktıyı ve boyutlarını döndürür. Yerel bellek hatada da bırakılır.
  static Future<(Float32List, List<int>)> _run(OrtSession session, Float32List data, List<int> shape) async {
    final input = await OrtValue.fromList(data, shape);
    final Map<String, OrtValue> outputs;
    try {
      outputs = await session.run({session.inputNames.first: input});
    } finally {
      await input.dispose();
    }
    try {
      final value = outputs.values.first;
      final flat = await value.asFlattenedList();
      return (flat is Float32List ? flat : Float32List.fromList(flat.cast<double>()), value.shape);
    } finally {
      for (final value in outputs.values) {
        await value.dispose();
      }
    }
  }

  @override
  Future<List<OcrLine>> recognize(Uint8List rgba, int width, int height, {bool Function()? shouldStop}) async {
    void checkCancelled() {
      if (shouldStop?.call() ?? false) throw const OcrCancelled();
    }

    await _ensureLoaded();
    checkCancelled();
    final det = _det!;
    final rec = _rec!;
    final dict = _dict!;

    // 1) Algılama: ön işlem arka planda, çıkarım ONNX Runtime'ın yerel iş parçacığında.
    final input = await _detInputInBackground(rgba, width, height, detLongSide);
    final (prob, _) = await _run(det, input.data, [1, 3, input.height, input.width]);
    final boxes = await _detectInBackground(prob, input.width, input.height, input.scaleX, input.scaleY);
    if (boxes.isEmpty) return const [];
    checkCancelled();

    // 2) Satırları kırp (arka planda), benzer en-boy oranlarını birlikte tanı. Dikey
    //    satırların birden çok okuma yönü denenir.
    final crops = await _cropInBackground(rgba, width, height, [for (final b in boxes) b.points]);
    final order = List<int>.generate(crops.length, (i) => i)
      ..sort((a, b) => crops[a].crop.ratio.compareTo(crops[b].crop.ratio));
    final best = List<({String text, double confidence, List<OcrPoint> quad})?>.filled(boxes.length, null);
    final batches = planRecBatches(
      [for (final i in order) crops[i].crop],
      classes: dict.length + 2,
      maxBytes: _maxBatchBytes,
    );
    for (final batch in batches) {
      checkCancelled();
      final items = [for (final k in batch) crops[order[k]]];
      final input = await _recBatchInBackground([for (final item in items) item.crop]);
      final (probs, shape) = await _run(rec, input.data, [input.count, 3, kRecHeight, input.width]);
      final decoded = await _decodeInBackground(probs, shape, dict); // çıktı: N × T × C
      for (final (k, item) in items.indexed) {
        final (:text, :confidence) = decoded[k];
        if (text.isEmpty || confidence <= (best[item.box]?.confidence ?? 0)) continue;
        best[item.box] = (text: text, confidence: confidence, quad: item.quad);
      }
    }

    final kept = [
      for (final line in best)
        if (line != null && line.confidence >= minConfidence) line,
    ];
    // Türkçe olup olmadığına sayfanın tamamına bakarak karar verilir.
    final turkish = looksTurkish([for (final line in kept) line.text]);
    return [
      for (final line in kept)
        OcrLine(
          text: normalizeTurkishOcr(line.text, turkish: turkish),
          confidence: line.confidence,
          box: line.quad,
        ),
    ];
  }

  @override
  Future<void> dispose() async {
    try {
      await _loading;
    } catch (_) {
      // Yüklenememişti; kapatacak bir şey yok.
    }
    _loading = null;
    await _closeSessions();
  }
}

// Arka plan işleri. Isolate'e giden kapanışlar yalnızca bu üst düzey fonksiyonlarda
// oluşturulur: bir metodun içinde oluşturulsalar motor nesnesini (gönderilemeyen
// Future alanıyla birlikte) yakalayabilir ve "object is unsendable" hatası verirler.

Future<DetInput> _detInputInBackground(Uint8List rgba, int width, int height, int longSide) =>
    Isolate.run(() => prepareDetInput(rgba, width, height, longSide: longSide));

Future<List<OcrBox>> _detectInBackground(Float32List prob, int w, int h, double scaleX, double scaleY) =>
    Isolate.run(() => detectBoxes(prob, w, h, scaleX: scaleX, scaleY: scaleY));

Future<List<OrientedCrop>> _cropInBackground(Uint8List rgba, int width, int height, List<List<OcrPoint>> quads) =>
    Isolate.run(() => [for (final (i, q) in quads.indexed) ...orientedCrops(rgba, width, height, i, q)]);

Future<List<({String text, double confidence})>> _decodeInBackground(
  Float32List probs,
  List<int> shape,
  List<String> dict,
) => Isolate.run(() => ctcDecode(probs, shape[0], shape[1], shape[2], dict));

Future<RecBatch> _recBatchInBackground(List<LineCrop> crops) => Isolate.run(() => prepareRecBatch(crops));

/// Uygulama boyunca tek OCR motoru (modeller ilk kullanımda yüklenir).
final ocrEngineProvider = Provider<OcrEngine>((ref) {
  final engine = PaddleOcrEngine();
  ref.onDispose(engine.dispose);
  return engine;
});
