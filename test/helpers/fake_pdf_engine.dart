import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pdfree/core/errors/app_failure.dart';
import 'package:pdfree/core/pdf/export/export_plan.dart';
import 'package:pdfree/core/pdf/models/source_document.dart';
import 'package:pdfree/core/pdf/pdf_engine.dart';

/// PDFium'a dokunmadan [PdfEngine] davranışını taklit eden sahte motor.
class FakePdfEngine implements PdfEngine {
  FakePdfEngine({this.pageCount = 5, this.password, this.errorToThrow});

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
  int _next = 0;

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
    final id = 'fake-${_next++}';
    openedIds.add(id);
    return SourceDocument(
      id: id,
      path: path,
      fileName: name,
      pageCount: pageCount,
      isEncrypted: password != null,
      fileSize: await File(path).length(),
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

  @override
  Future<String> exportToTemp(ExportPlan plan, {required String nearPath}) async {
    exportedPlans.add(plan);
    // Gerçek bir PDF yazmak yerine kaynağı kopyalar (yeniden açılabilsin diye).
    final temp = '$nearPath.fake.tmp';
    await File(temp).writeAsBytes(await File(nearPath).exists() ? await File(nearPath).readAsBytes() : const []);
    return temp;
  }
}
