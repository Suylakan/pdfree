import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../../errors/app_failure.dart';
import '../models/source_document.dart';
import '../pdf_engine.dart';

/// [PdfEngine]'in pdfrx (PDFium) uygulaması.
///
/// PDFium çağrıları pdfrx'in kendi arka plan isolate'inde çalışır; bu yüzden
/// büyük belgelerde bile arayüz donmaz.
class PdfrxPdfEngine implements PdfEngine {
  final Map<String, PdfDocument> _documents = {};
  int _nextId = 0;

  @override
  Future<SourceDocument> open(String path, {required PasswordPrompt promptPassword}) async {
    final fileName = p.basename(path);
    var attempt = 0;
    var cancelled = false;

    final PdfDocument document;
    try {
      document = await PdfDocument.openFile(
        path,
        // pdfrx önce boş şifreyle dener; olmazsa bu fonksiyonu doğru şifre
        // gelene ya da null dönene kadar tekrar tekrar çağırır.
        passwordProvider: () async {
          attempt++;
          final password = await promptPassword(PasswordRequest(fileName: fileName, attempt: attempt));
          if (password == null) cancelled = true;
          return password;
        },
        // Büyük belgelerde yalnızca ilk sayfa hemen yüklenir, gerisi arka planda.
        useProgressiveLoading: true,
      );
    } on PdfPasswordException {
      if (cancelled) throw const PasswordCancelledFailure();
      rethrow;
    }

    // Kalan sayfaların ölçülerini arka planda yükle (görüntüleyici de çağırabilir; güvenli).
    unawaited(document.loadPagesProgressively());

    final id = 'src-${_nextId++}';
    _documents[id] = document;

    return SourceDocument(
      id: id,
      path: path,
      fileName: fileName,
      pageCount: document.pages.length,
      isEncrypted: document.isEncrypted,
      fileSize: await File(path).length(),
    );
  }

  /// Görüntüleyici için pdfrx belgesi. Yalnızca sunum katmanı kullanır.
  PdfDocument? documentOf(String sourceId) => _documents[sourceId];

  @override
  Future<void> close(String sourceId) async {
    final document = _documents.remove(sourceId);
    await document?.dispose();
  }

  Future<void> closeAll() async {
    final documents = _documents.values.toList();
    _documents.clear();
    for (final d in documents) {
      await d.dispose();
    }
  }
}

/// pdfrx'e özgü motor (görüntüleyici bu sağlayıcıdan belge tutamacını alır).
final pdfrxEngineProvider = Provider<PdfrxPdfEngine>((ref) {
  final engine = PdfrxPdfEngine();
  ref.onDispose(engine.closeAll);
  return engine;
});

/// İş mantığının kullandığı soyut motor. Testlerde sahte motorla değiştirilir.
final pdfEngineProvider = Provider<PdfEngine>((ref) => ref.watch(pdfrxEngineProvider));
