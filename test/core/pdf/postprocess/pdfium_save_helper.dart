import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/pdfrx/native_util.dart';
import 'package:pdfrx/pdfrx.dart';

/// Testlerde uygulamanın kaydetme yolunu taklit eder: belgeyi ham PDFium ile açar,
/// sayfaları siler ve `FPDF_SaveAsCopy(..., FPDF_REMOVE_SECURITY)` ile TAM kaydeder.
class PdfiumSaveJob {
  const PdfiumSaveJob(this.inputPath, this.outputPath, this.deletePageIndices, {this.password});

  final String inputPath;
  final String outputPath;
  final List<int> deletePageIndices;
  final String? password;
}

BackgroundWorkerTask<String?> createPdfiumSaveTask(PdfiumSaveJob job, int? _) => _PdfiumSaveTask(job);

class _PdfiumSaveTask extends BackgroundWorkerTask<String?> {
  _PdfiumSaveTask(this.job);

  final PdfiumSaveJob job;
  String? _error;

  @override
  String? get result => _error;

  @override
  void dispose() {}

  @override
  bool run() {
    final doc = loadNativeDocument(NativeSource(job.inputPath, job.password));
    if (doc == null) {
      _error = 'açılamadı (PDFium hata ${pdfium.FPDF_GetLastError()})';
      return true;
    }
    try {
      final indices = [...job.deletePageIndices]..sort();
      for (final i in indices.reversed) {
        pdfium.FPDFPage_Delete(doc, i);
      }
      if (!saveNativeDocument(doc, job.outputPath)) _error = 'kaydedilemedi';
    } finally {
      pdfium.FPDF_CloseDocument(doc);
    }
    return true;
  }
}

/// [inputPath]'teki belgeden [deletePageIndices] sayfalarını silip [outputPath]'e tam kaydeder.
Future<void> pdfiumDeleteAndSave(String inputPath, String outputPath, List<int> deletePageIndices) async {
  final runner = PdfrxEntryFunctions.instance as PdfrxCooperativeTaskRunner;
  final error = await runner.computeCooperativeTask(
    createPdfiumSaveTask,
    PdfiumSaveJob(inputPath, outputPath, deletePageIndices),
  );
  if (error != null) fail('PDFium kaydı başarısız: $error');
}
