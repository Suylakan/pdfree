import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'pdf_crypto.dart';
import 'pdf_document.dart';
import 'pdf_filters.dart';
import 'pdf_gc.dart';
import 'pdf_image_recompress.dart';
import 'pdf_objects.dart';
import 'pdf_text_patch.dart';
import 'pdf_writer.dart';

/// PDFium'un tam kaydını son işlemden geçiren saf Dart yeniden yazıcı.
///
/// - Silinen sayfaların artıklarını (içerik, resim, açıklama, form widget'ı,
///   yer imi) ve ulaşılamayan her nesneyi atar (gizlilik: silinen sayfa geri getirilemez).
/// - Sıkıştırılmamış akışları kayıpsız Flate ile sıkıştırır.
/// - İsteğe bağlı olarak resimleri küçültür / yeniden sıkıştırır.
/// - İsteğe bağlı olarak AES-256 (V5/R6) ile şifreler.

/// Resim sıkıştırma seviyesi.
enum ImageCompression { none, high, balanced, small }

class RewriteOptions {
  const RewriteOptions({
    this.imageCompression = ImageCompression.none,
    this.userPassword,
    this.textPatches = const [],
  });

  final ImageCompression imageCompression;

  /// null or empty = no encryption. Otherwise AES-256 (V5/R6), owner password = user password, all permissions.
  final String? userPassword;

  /// İçerik akışına yerinde uygulanacak özgün metin düzenlemeleri.
  final List<PageTextPatch> textPatches;
}

class RewriteResult {
  const RewriteResult({
    required this.inputBytes,
    required this.outputBytes,
    required this.imagesRecompressed,
    required this.objectsDropped,
  });

  final int inputBytes;
  final int outputBytes;
  final int imagesRecompressed;
  final int objectsDropped;

  @override
  String toString() =>
      'RewriteResult(input: $inputBytes, output: $outputBytes, images: $imagesRecompressed, dropped: $objectsDropped)';
}

class PdfRewriteException implements Exception {
  const PdfRewriteException(this.message);

  final String message;

  @override
  String toString() => 'PdfRewriteException: $message';
}

/// Runs on a background isolate (Isolate.run or spawn); progress 0..1 delivered on the calling isolate.
Future<RewriteResult> rewritePdf({
  required String inputPath,
  required String outputPath,
  RewriteOptions options = const RewriteOptions(),
  void Function(double progress)? onProgress,
}) async {
  // Tek port: ilerleme, sonuç ve (çökme durumunda) hata/çıkış iletileri sırayla gelir.
  final port = ReceivePort();
  final completer = Completer<RewriteResult>();
  port.listen((message) {
    if (completer.isCompleted) return;
    if (message is double) {
      onProgress?.call(message);
    } else if (message is RewriteResult) {
      completer.complete(message);
    } else if (message is PdfRewriteException) {
      completer.completeError(message);
    } else if (message is List && message.isNotEmpty) {
      completer.completeError(PdfRewriteException('PDF işlenirken hata: ${message.first}'));
    } else {
      completer.completeError(const PdfRewriteException('PDF işleme beklenmedik şekilde durdu'));
    }
  });
  try {
    await Isolate.spawn(
      _isolateMain,
      _IsolateJob(port.sendPort, inputPath, outputPath, options, onProgress != null),
      onExit: port.sendPort,
      onError: port.sendPort,
      errorsAreFatal: true,
      debugName: 'pdf-rewriter',
    );
  } catch (e) {
    port.close();
    throw PdfRewriteException('Arka plan işlemi başlatılamadı: $e');
  }
  try {
    return await completer.future;
  } finally {
    port.close();
  }
}

/// Same work synchronously (used inside the isolate and in tests).
RewriteResult rewritePdfSync({
  required String inputPath,
  required String outputPath,
  RewriteOptions options = const RewriteOptions(),
  void Function(double progress)? onProgress,
}) {
  try {
    return _RewriteJob(inputPath, outputPath, options, onProgress).run();
  } on PdfRewriteException {
    rethrow;
  } on PdfFormatException catch (e) {
    throw PdfRewriteException(e.message);
  } on FileSystemException catch (e) {
    throw PdfRewriteException('Dosya hatası: ${e.message} (${e.path ?? ''})');
  } catch (e) {
    throw PdfRewriteException('PDF yeniden yazılamadı: $e');
  }
}

// ---------------------------------------------------------------------- Isolate

class _IsolateJob {
  const _IsolateJob(this.port, this.inputPath, this.outputPath, this.options, this.wantsProgress);

  final SendPort port;
  final String inputPath;
  final String outputPath;
  final RewriteOptions options;
  final bool wantsProgress;
}

void _isolateMain(_IsolateJob job) {
  Object message;
  try {
    message = rewritePdfSync(
      inputPath: job.inputPath,
      outputPath: job.outputPath,
      options: job.options,
      onProgress: job.wantsProgress ? job.port.send : null,
    );
  } on PdfRewriteException catch (e) {
    message = e;
  }
  // Son ileti: onExit'ten önce teslim edilmesi garanti.
  Isolate.exit(job.port, message);
}

// ---------------------------------------------------------------------- İş

const _levels = {
  ImageCompression.high: ImageLevelSettings(maxSide: 2400, quality: 85, flateToJpeg: false),
  ImageCompression.balanced: ImageLevelSettings(maxSide: 1600, quality: 72, flateToJpeg: true),
  ImageCompression.small: ImageLevelSettings(maxSide: 1100, quality: 55, flateToJpeg: true),
};

class _RewriteJob {
  _RewriteJob(this.inputPath, this.outputPath, this.options, this.onProgress);

  final String inputPath;
  final String outputPath;
  final RewriteOptions options;
  final void Function(double progress)? onProgress;

  /// Kayıpsız sıkıştırma bellekte yapılır; bundan büyük ham akışlar olduğu gibi kopyalanır.
  static const int _maxDeflateBytes = 64 * 1024 * 1024;

  /// Bir resmin ilerlemedeki ağırlığı (nesne = 1).
  static const int _imageWeight = 25;

  double _lastProgress = -1;

  late PdfInputDocument _doc;
  late PdfGarbageCollector _gc;
  late PdfSerializer _serializer;
  PdfEncryptor? _encryptor;
  late PdfOutputSink _sink;

  void _report(double value) {
    final cb = onProgress;
    if (cb == null) return;
    final v = value.clamp(0.0, 1.0);
    if (v < 1 && v - _lastProgress < 0.01) return;
    if (v == _lastProgress) return;
    _lastProgress = v;
    cb(v);
  }

  RewriteResult run() {
    if (p.equals(p.canonicalize(inputPath), p.canonicalize(outputPath))) {
      throw const PdfRewriteException('Girdi ve çıktı aynı dosya olamaz');
    }
    _report(0);
    final inputBytes = File(inputPath).lengthSync();
    _doc = PdfInputDocument.open(inputPath);
    try {
      // 0) Metin düzenlemeleri: eski akışlar sahipsiz kalır ve aşağıda atılır.
      if (options.textPatches.isNotEmpty) {
        applyTextPatches(_doc, PdfGarbageCollector.pageNumbers(_doc), options.textPatches);
      }
      // 1) Canlı/ölü nesneler, anahat budama, ulaşılabilirlik.
      _gc = PdfGarbageCollector(_doc)..run();
      _report(0.1);
      return _write(inputBytes);
    } finally {
      _doc.close();
    }
  }

  RewriteResult _write(int inputBytes) {
    final password = options.userPassword;
    final encryptor = password == null || password.isEmpty ? null : PdfEncryptor.create(password);
    _encryptor = encryptor;
    final catalog = _doc.resolve(_gc.rootRef)! as PdfDict;
    var version = _doc.version;
    if (encryptor != null) {
      // AES-256 (AESV3) en az PDF 1.7 + Adobe uzantı düzeyi 8 ister.
      if (_versionLess(version, '1.7')) version = '1.7';
      if (!catalog.containsKey('Extensions')) {
        catalog['Extensions'] = PdfDict({
          'ADBE': PdfDict({'BaseVersion': const PdfName('1.7'), 'ExtensionLevel': 8}),
        });
      }
      final catalogVersion = catalog['Version'];
      if (catalogVersion is PdfName && _versionLess(catalogVersion.value, '1.7')) {
        catalog['Version'] = const PdfName('1.7');
      }
    }
    _serializer = PdfSerializer(
      refAction: _gc.actionFor,
      encryptString: encryptor?.encrypt,
      genOf: _doc.genOf,
    );

    final nums = _gc.reachable.toList()..sort();
    final settings = _levels[options.imageCompression];
    final recompressor = settings == null ? null : PdfImageRecompressor(_doc, settings);
    final candidates = <int>{};
    if (recompressor != null) {
      for (final num in nums) {
        final obj = _doc.getObject(num);
        if (obj is PdfStream && recompressor.isCandidate(obj)) candidates.add(num);
      }
    }
    final totalUnits = nums.length + candidates.length * _imageWeight + 1;
    var doneUnits = 0;
    var imagesRecompressed = 0;

    _sink = PdfOutputSink(outputPath);
    try {
      // Başlık + ikili yorum satırı (%âãÏÓ).
      _sink
        ..ascii('%PDF-$version\n')
        ..add(const [0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]);

      final offsets = <int, int>{};
      for (final num in nums) {
        final obj = _doc.getObject(num);
        if (obj == null) continue; // ulaşılabilir kümede olamaz; güvenlik için
        offsets[num] = _sink.position;
        final gen = _doc.genOf(num);
        if (obj is PdfStream) {
          if (candidates.contains(num)) {
            if (recompressor!.process(obj, isMask: _gc.maskImages.contains(num))) imagesRecompressed++;
            doneUnits += _imageWeight;
          }
          _writeStream(num, gen, obj);
        } else {
          _sink
            ..ascii('$num $gen obj\n')
            ..add(_serializer.serialize(obj))
            ..ascii('\nendobj\n');
        }
        doneUnits++;
        _report(0.1 + 0.88 * doneUnits / totalUnits);
      }

      var maxNum = nums.isEmpty ? 0 : nums.last;
      PdfRef? encryptRef;
      if (encryptor != null) {
        maxNum++;
        encryptRef = PdfRef(maxNum, 0);
        offsets[maxNum] = _sink.position;
        // /Encrypt sözlüğü şifrelenmez.
        _sink
          ..ascii('$maxNum 0 obj\n')
          ..add(PdfSerializer().serialize(encryptor.encryptDict()))
          ..ascii('\nendobj\n');
      }

      final xrefOffset = _sink.position;
      _writeXref(offsets, maxNum + 1);
      _writeTrailer(maxNum + 1, encryptRef, xrefOffset);
      final outputBytes = _sink.position;
      _sink.close();
      _report(1);
      return RewriteResult(
        inputBytes: inputBytes,
        outputBytes: outputBytes,
        imagesRecompressed: imagesRecompressed,
        objectsDropped: max(0, _doc.inUseCount - offsets.length + (encryptRef == null ? 0 : 1)),
      );
    } catch (_) {
      _sink.abort();
      rethrow;
    }
  }

  void _writeStream(int num, int gen, PdfStream stream) {
    final dict = stream.dict;
    var data = stream.data;
    // Kayıpsız: filtresiz akış → Flate (küçülürse). XMP meta verisi hiç sıkıştırılmaz.
    if (data == null &&
        stream.length > 0 &&
        stream.length <= _maxDeflateBytes &&
        filterNames(_doc.resolve(dict['Filter'])).isEmpty &&
        dict.nameOf('Type') != 'Metadata' &&
        !dict.containsKey('F')) {
      final packed = deflateChunks((add) => _doc.readRawChunks(stream, add), limit: stream.length);
      if (packed != null && packed.length < stream.length) {
        data = packed;
        dict['Filter'] = const PdfName('FlateDecode');
        dict.remove('DecodeParms'); // filtresiz akışta anlamsızdı; Flate'e uygulanmamalı
      }
    }
    final plainLength = data?.length ?? stream.length;
    final encryptor = _encryptor;
    dict['Length'] = encryptor == null ? plainLength : PdfEncryptor.encryptedLength(plainLength);

    _sink
      ..ascii('$num $gen obj\n')
      ..add(_serializer.serialize(dict))
      ..ascii('\nstream\n');
    if (encryptor == null) {
      if (data != null) {
        _sink.add(data);
      } else {
        _doc.readRawChunks(stream, _sink.add);
      }
    } else {
      final enc = encryptor.startStream();
      if (data != null) {
        _sink.add(enc.add(data));
      } else {
        _doc.readRawChunks(stream, (chunk) => _sink.add(enc.add(chunk)));
      }
      _sink.add(enc.finish());
    }
    _sink.ascii('\nendstream\nendobj\n');
    stream.data = null; // bellek: her seferinde tek resim
  }

  /// Klasik xref: tam 20 baytlık kayıtlar; boşluklar serbest (free) kayıt olur.
  void _writeXref(Map<int, int> offsets, int size) {
    // Aşırı seyrek numaralarda (patolojik girdi) yalnızca dolu aralıklar yazılır.
    final dense = size <= offsets.length * 4 + 10000;
    final free = <int>[0];
    if (dense) {
      for (var n = 1; n < size; n++) {
        if (!offsets.containsKey(n)) free.add(n);
      }
    }
    final nextFree = <int, int>{};
    for (var i = 0; i < free.length; i++) {
      nextFree[free[i]] = i + 1 < free.length ? free[i + 1] : 0;
    }

    String entry(int n) {
      final off = offsets[n];
      if (off != null) return '${_pad(off, 10)} ${_pad(_doc.genOf(n), 5)} n\r\n';
      final int gen;
      if (n == 0) {
        gen = 65535;
      } else {
        final e = _doc.entries[n];
        // Atılan nesnenin numarası bir sonraki kuşakla serbest bırakılır.
        gen = e != null && e.inUse ? min(e.gen + 1, 65535) : 0;
      }
      return '${_pad(nextFree[n] ?? 0, 10)} ${_pad(gen, 5)} f\r\n';
    }

    final numbers = dense ? [for (var n = 0; n < size; n++) n] : ([0, ...offsets.keys]..sort());
    _sink.ascii('xref\n');
    var i = 0;
    while (i < numbers.length) {
      var j = i;
      while (j + 1 < numbers.length && numbers[j + 1] == numbers[j] + 1) {
        j++;
      }
      _sink.ascii('${numbers[i]} ${j - i + 1}\n');
      final buf = StringBuffer();
      for (var k = i; k <= j; k++) {
        buf.write(entry(numbers[k]));
        if (buf.length >= 64 * 1024) {
          _sink.ascii(buf.toString());
          buf.clear();
        }
      }
      _sink.ascii(buf.toString());
      i = j + 1;
    }
  }

  void _writeTrailer(int size, PdfRef? encryptRef, int xrefOffset) {
    final trailer = PdfDict({'Size': size, 'Root': PdfRef(_gc.rootRef.num, _doc.genOf(_gc.rootRef.num))});
    final info = _gc.infoRef;
    if (info != null) trailer['Info'] = PdfRef(info.num, _doc.genOf(info.num));
    trailer['ID'] = _fileId();
    if (encryptRef != null) trailer['Encrypt'] = encryptRef;
    final out = BytesBuilder(copy: false);
    PdfSerializer().writeDict(out, trailer);
    _sink
      ..ascii('trailer\n')
      ..add(out.takeBytes())
      ..ascii('\nstartxref\n$xrefOffset\n%%EOF\n');
  }

  /// Var olan /ID korunur (şifrelenmez); yoksa iki rastgele 16 baytlık dize.
  List<Object> _fileId() {
    final id = _doc.resolve(_doc.trailer['ID']);
    if (id is List && id.length >= 2) {
      final a = _doc.resolve(id[0]);
      final b = _doc.resolve(id[1]);
      if (a is PdfString && b is PdfString && a.bytes.isNotEmpty && b.bytes.isNotEmpty) {
        return [PdfString(a.bytes, hex: true), PdfString(b.bytes, hex: true)];
      }
    }
    final rnd = Random.secure();
    return [PdfString(randomBytes(rnd, 16), hex: true), PdfString(randomBytes(rnd, 16), hex: true)];
  }

  static String _pad(int v, int width) => v.toString().padLeft(width, '0');

  static bool _versionLess(String a, String b) {
    final pa = a.split('.');
    final pb = b.split('.');
    final ma = int.tryParse(pa.first) ?? 1;
    final mb = int.tryParse(pb.first) ?? 1;
    if (ma != mb) return ma < mb;
    final na = pa.length > 1 ? int.tryParse(pa[1]) ?? 0 : 0;
    final nb = pb.length > 1 ? int.tryParse(pb[1]) ?? 0 : 0;
    return na < nb;
  }
}
