import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pdfree/core/errors/app_failure.dart';
import 'package:pdfree/core/pdf/export/export_plan.dart';
import 'package:pdfree/core/pdf/models/form_field.dart';
import 'package:pdfree/core/pdf/models/glyph_directions.dart';
import 'package:pdfree/core/pdf/models/source_document.dart';
import 'package:pdfree/core/pdf/pdf_engine.dart';
import 'package:pdfree/core/pdf/text_lines.dart';

/// PDFium'a dokunmadan [PdfEngine] davranışını taklit eden sahte motor.
class FakePdfEngine implements PdfEngine {
  FakePdfEngine({this.pageCount = 5, this.password, this.errorToThrow, this.ownerAccess = false});

  /// Şifreli belge sahip şifresiyle açılmış gibi davranır.
  final bool ownerAccess;

  final int pageCount;

  /// Verilirse belge şifreli kabul edilir.
  final String? password;

  /// Verilirse open() bu hatayı fırlatır.
  final Object? errorToThrow;

  final List<String> openedIds = [];
  final List<String> closedIds = [];
  final List<PasswordRequest> passwordRequests = [];
  final Map<String, List<PageSpec>> views = {};
  final List<ExportPlan> exportedPlans = [];

  /// Verilirse dışa aktarma bu tamamlanana kadar bekler (kaydetme sırasında olanları test etmek için).
  Completer<void>? exportGate;

  int _next = 0;

  /// Açılıp henüz kapatılmamış kaynaklar (sızıntı kontrolü için).
  Set<String> get openIds => openedIds.toSet().difference(closedIds.toSet());

  @override
  Future<SourceDocument> open(String path, {required PasswordPrompt promptPassword}) async {
    if (errorToThrow != null) throw errorToThrow!;
    final name = p.basename(path);
    if (password != null) {
      var attempt = 0;
      while (true) {
        final request = PasswordRequest(fileName: name, attempt: ++attempt);
        passwordRequests.add(request);
        final given = await promptPassword(request);
        if (given == null) throw const PasswordCancelledFailure();
        if (given == password) break;
      }
    }
    // Gerçek motor gibi: dosya okunamazsa tutamaç hiç kayda geçmez (sızıntı sayılmaz).
    final fileSize = await File(path).length();
    final id = 'fake-${_next++}';
    openedIds.add(id);
    return SourceDocument(
      id: id,
      path: path,
      fileName: name,
      pageCount: pageCount,
      isEncrypted: password != null,
      fileSize: fileSize,
      ownerAccess: ownerAccess,
    );
  }

  @override
  Future<void> close(String sourceId) async => closedIds.add(sourceId);

  @override
  Future<void> createView(String viewId) async => views[viewId] = [];

  @override
  void updateView(String viewId, List<PageSpec> pages) => views[viewId] = pages;

  @override
  Future<void> disposeView(String viewId) async => views.remove(viewId);

  /// Kaynak kimliğine göre döndürülecek form bilgisi (varsayılan: form yok).
  FormInfo form = FormInfo.empty;

  @override
  Future<FormInfo> readForm(String sourceId) async => form;

  /// Sayfa dizini → metin nesneleri (metin düzenleme testleri için).
  Map<int, List<PdfTextObject>> textObjects = {};

  @override
  Future<List<PdfTextObject>> readTextObjects(String sourceId, int pageIndex) async => textObjects[pageIndex] ?? const [];

  /// Sayfa dizini → karakterlerin okuma yönleri.
  Map<int, List<int>> glyphTurns = {};

  @override
  Future<GlyphDirections> readGlyphDirections(String sourceId, int pageIndex) async =>
      GlyphDirections(glyphTurns[pageIndex] ?? const []);

  @override
  Future<String> exportToTemp(ExportPlan plan, {required String nearPath, void Function(double)? onProgress}) async {
    exportedPlans.add(plan);
    final gate = exportGate;
    if (gate != null) await gate.future;
    // Gerçek bir PDF yazmak yerine kaynağı kopyalar (yeniden açılabilsin diye).
    final temp = '$nearPath.fake.tmp';
    await File(temp).writeAsBytes(await File(nearPath).exists() ? await File(nearPath).readAsBytes() : const []);
    return temp;
  }
}
