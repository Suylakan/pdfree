import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/file_picker_service.dart';
import '../../../core/pdf/models/page_overlay.dart';
import '../../../core/utils/ids.dart';
import '../../insert/presentation/insert_flow.dart';
import '../../scan/application/scan_processing.dart';
import '../domain/convert_item.dart';
import '../domain/convert_layout.dart';
import 'convert_pdf_builder.dart';

/// Düzenlenmiş (taranmış) sayfaların PDF'e gömülen JPEG'i: en uzun kenar ve kalite.
const int kConvertMaxSide = 2400;
const int kConvertJpegQuality = 85;

/// Resmin dik (EXIF yönü uygulanmış) piksel boyutu. Yalnızca dosya başlığı çözülür.
///
/// Resim okunamıyorsa / desteklenmeyen biçimdeyse hata fırlatır.
Future<ui.Size> probeImageSize(String path) async {
  final buffer = await ui.ImmutableBuffer.fromFilePath(path);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final size = ui.Size(descriptor.width.toDouble(), descriptor.height.toDouble());
    descriptor.dispose();
    if (size.isEmpty) throw const FormatException('Boş resim');
    return size;
  } finally {
    buffer.dispose();
  }
}

/// "Resimlerden PDF" ekranının durumu: sayfa listesi, seçenekler ve arka plan işleri.
///
/// Ekran kapanınca (autoDispose) bu ekran için oluşturulmuş geçici resimler silinir.
class ConvertController extends Notifier<ConvertState> {
  /// Son çözülen kaynak (yalnızca BİR tane: tam çözünürlüklü RGB büyük yer kaplar).
  ({String path, Future<ScanSource> source})? _sourceCache;

  /// Düzenlenmiş sayfaların arka planda hazırlanmış tam çözünürlüklü çıktısı.
  final Map<String, ({int revision, ProcessedScan scan})> _outputs = {};

  /// Arka plan işleme kuyruğu: aynı anda en çok bir iş çalışır, en çok bir iş bekler.
  _Job? _running;
  _Job? _pending;

  bool _disposed = false;

  /// Son durumun sayfaları: kapanışta (ref artık kullanılamazken) geçici dosyaları silmek için.
  List<ConvertItem> _items = const [];

  late PickerCopies _copies;

  @override
  ConvertState build() {
    _disposed = false;
    _items = const [];
    _copies = ref.read(pickerCopiesProvider);
    ref.onDispose(_dispose);
    return const ConvertState();
  }

  void _emit(ConvertState next) {
    state = next;
    _items = next.items;
  }

  // ================================================================ Ekleme

  /// Resim dosyalarını sona ekler. Okunamayan dosya sayısını döndürür.
  ///
  /// [ownsFiles]: dosyalar bu ekran için oluşturulmuş geçici kopyalar (kaldırılınca silinir).
  Future<int> addFiles(List<String> paths, {bool ownsFiles = false}) async {
    var failed = 0;
    final added = <ConvertItem>[];
    for (final path in paths) {
      try {
        final size = await probeImageSize(path);
        added.add(
          ConvertItem(
            id: newId('pg'),
            path: path,
            width: size.width.round(),
            height: size.height.round(),
            ownsFile: ownsFiles,
          ),
        );
      } catch (_) {
        failed++;
        await _releaseFile(path, owned: ownsFiles);
      }
    }
    if (!ref.mounted) {
      for (final item in added) {
        await _releaseFile(item.path, owned: item.ownsFile);
      }
      return failed;
    }
    if (added.isNotEmpty) _emit(state.added(added));
    return failed;
  }

  /// Kamerayla çekilip tarama düzenleyicisinde onaylanan sayfayı ekler ve tam çözünürlüklü
  /// çıktısını hemen arka planda hazırlamaya başlar (PDF oluştururken beklenmesin).
  ConvertItem addScanned({
    required String path,
    required ScanSource source,
    required ScanQuad quad,
    required ScanFilter filter,
    int quarterTurns = 0,
    ProcessedScan? preview,
  }) {
    final item = ConvertItem(
      id: newId('pg'),
      path: path,
      width: source.width,
      height: source.height,
      fromCamera: true,
      ownsFile: true,
      quad: quad,
      filter: filter,
      quarterTurns: quarterTurns & 3,
      preview: preview,
    );
    _emit(state.added([item]));
    _rememberSource(path, source);
    if (item.isEdited) _schedule(item, source);
    return item;
  }

  // ================================================================ Düzenleme

  /// Tarama düzenleyicisinin sonucunu sayfaya uygular.
  void applyEdit(
    String id, {
    required ScanQuad quad,
    required ScanFilter filter,
    required int quarterTurns,
    ProcessedScan? preview,
    ScanSource? source,
  }) {
    final item = state.itemById(id);
    if (item == null) return;
    final changed = item.quad != quad || item.filter != filter;
    var next = item.copyWith(
      quad: quad,
      filter: filter,
      quarterTurns: quarterTurns & 3,
      revision: changed ? item.revision + 1 : item.revision,
    );
    next = next.isEdited
        ? next.copyWith(preview: preview ?? (changed ? null : item.preview), clearPreview: changed && preview == null)
        : next.copyWith(clearPreview: true);
    _emit(state.replaced(next));
    if (changed) _outputs.remove(id);
    if (changed && next.isEdited && source != null) _schedule(next, source);
  }

  void rotate(String id, [int turns = 1]) => _emit(state.rotated(id, turns));

  void move(int from, int to) => _emit(state.moved(from, to));

  void setOptions(ConvertOptions options) => _emit(state.copyWith(options: options));

  void remove(String id) {
    final item = state.itemById(id);
    if (item == null) return;
    _emit(state.removed(id));
    _outputs.remove(id);
    if (_pending?.id == id) _pending = null;
    // Aynı dosya başka bir sayfada da kullanılıyorsa (masaüstünde iki kez eklenmiş) dokunma.
    if (state.items.any((i) => i.path == item.path)) return;
    if (_sourceCache?.path == item.path) _sourceCache = null;
    unawaited(_releaseFile(item.path, owned: item.ownsFile));
  }

  // ================================================================ Kaynaklar

  /// [path] resmini tarama için çözer (arka planda). Son çözülen kaynak önbellekte tutulur.
  Future<ScanSource> sourceFor(String path) {
    final cached = _sourceCache;
    if (cached != null && cached.path == path) return cached.source;
    final future = File(path).readAsBytes().then(_decodeScanSource);
    _sourceCache = (path: path, source: future);
    // Hata önbellekte kalmasın.
    unawaited(
      future.then(
        (_) {},
        onError: (Object _) {
          if (_sourceCache?.source == future) _sourceCache = null;
        },
      ),
    );
    return future;
  }

  /// Kırpma düzenleyicisi için çözer. package:image'ın açamadığı biçimler (iPhone HEIC,
  /// AVIF…) önce Flutter'ın (platformun) çözücüsüyle dik JPEG'e çevrilir.
  static Future<ScanSource> _decodeScanSource(Uint8List bytes) async {
    try {
      return await ScanSource.decode(bytes);
    } on FormatException {
      final asset = await prepareImageAsset(bytes, photoAsJpeg: true);
      return ScanSource.decode(asset.bytes);
    }
  }

  /// Önbellekteki kaynağı bırakır (ör. kamera çekimi iptal edildi).
  void forgetSource(String path) {
    if (_sourceCache?.path == path) _sourceCache = null;
  }

  void _rememberSource(String path, ScanSource source) => _sourceCache = (path: path, source: Future.value(source));

  /// Listede olmayan bir dosyayı bırakır: geçici kopyaysa silinir.
  Future<void> discardFile(String path, {required bool owned}) async {
    forgetSource(path);
    if (_items.any((i) => i.path == path)) return;
    await _releaseFile(path, owned: owned);
  }

  // ================================================================ PDF

  /// Her sayfa için, PDF oluştururken sırayla çağrılacak resim hazırlayıcılar.
  List<ConvertPageLoader> pageLoaders() => [
    for (final item in state.items) () => _assetFor(item),
  ];

  Future<ConvertPageAsset> _assetFor(ConvertItem item) async {
    if (item.isEdited) {
      final scan = await _outputFor(item);
      return (
        asset: ImageAsset(bytes: scan.jpegBytes, isJpeg: true, pixelWidth: scan.width, pixelHeight: scan.height),
        quarterTurns: item.quarterTurns,
      );
    }
    final bytes = await File(item.path).readAsBytes();
    return prepareConvertAsset(bytes, quarterTurns: item.quarterTurns);
  }

  /// Düzenlenmiş sayfanın tam çözünürlüklü çıktısı: hazırsa hemen, değilse şimdi hesaplanır.
  Future<ProcessedScan> _outputFor(ConvertItem item) async {
    final done = _outputs[item.id];
    if (done != null && done.revision == item.revision) return done.scan;
    final running = _running;
    if (running != null && running.matches(item)) {
      final scan = await running.result.future;
      if (scan != null) return scan;
    }
    final pending = _pending;
    final ScanSource source;
    if (pending != null && pending.matches(item)) {
      _pending = null;
      source = pending.source;
    } else {
      source = await sourceFor(item.path);
    }
    return processScan(
      source,
      quad: item.quad,
      filter: item.filter,
      maxSide: kConvertMaxSide,
      jpegQuality: kConvertJpegQuality,
    );
  }

  void _schedule(ConvertItem item, ScanSource source) {
    // Bekleyen eski iş düşer (kaynağı bellekte beklemesin); gerekirse PDF oluştururken yapılır.
    _pending = _Job(item.id, item.revision, item.quad, item.filter, source);
    if (_running == null) unawaited(_pump());
  }

  Future<void> _pump() async {
    while (_pending != null && !_disposed) {
      final job = _running = _pending!;
      _pending = null;
      ProcessedScan? scan;
      try {
        scan = await processScan(
          job.source,
          quad: job.quad,
          filter: job.filter,
          maxSide: kConvertMaxSide,
          jpegQuality: kConvertJpegQuality,
        );
      } catch (_) {
        // Başarısız olursa PDF oluştururken yeniden denenir.
      }
      job.result.complete(scan);
      _running = null;
      if (scan != null && !_disposed && ref.mounted) {
        final current = state.itemById(job.id);
        if (current != null && current.revision == job.revision) {
          _outputs[job.id] = (revision: job.revision, scan: scan);
        }
      }
    }
  }

  // ================================================================ Temizlik

  Future<void> _releaseFile(String path, {required bool owned}) async {
    if (owned) {
      try {
        await File(path).delete();
      } on FileSystemException {
        // Silinemezse sorun değil: uygulamanın geçici klasöründe.
      }
    } else {
      // Mobilde dosya seçicinin önbellek kopyası ise silinir; masaüstü dosyalarına dokunulmaz.
      await _copies.delete(path);
    }
  }

  void _dispose() {
    _disposed = true;
    _sourceCache = null;
    _pending = null;
    _outputs.clear();
    for (final item in _items) {
      unawaited(_releaseFile(item.path, owned: item.ownsFile));
    }
    _items = const [];
  }
}

/// Arka planda hazırlanan tek sayfa.
class _Job {
  _Job(this.id, this.revision, this.quad, this.filter, this.source);

  final String id;
  final int revision;
  final ScanQuad quad;
  final ScanFilter filter;
  final ScanSource source;
  final Completer<ProcessedScan?> result = Completer();

  bool matches(ConvertItem item) =>
      item.id == id && item.revision == revision && item.quad == quad && item.filter == filter;
}

final convertControllerProvider = NotifierProvider.autoDispose<ConvertController, ConvertState>(
  ConvertController.new,
);
