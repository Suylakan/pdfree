import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_failure.dart';
import '../../../core/files/pdf_file_validator.dart';
import '../../../core/pdf/pdf_engine.dart';
import '../../../core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import '../../home/application/recent_files_controller.dart';
import '../domain/edit_session.dart';

final pdfFileValidatorProvider = Provider<PdfFileValidator>((ref) => const PdfFileValidator());

/// Açık belge oturumunu yönetir. `null` = açık belge yok.
///
/// Arayüz belgeyi doğrudan değiştirmez; her işlem bu denetleyiciden geçer.
/// (Sayfa işlemleri ve geri al / yinele sonraki özelliklerde buraya eklenecek.)
class DocumentController extends Notifier<EditSession?> {
  PdfEngine get _engine => ref.read(pdfEngineProvider);

  @override
  EditSession? build() => null;

  /// [path] dosyasını açar. Başarılıysa `null`, değilse hatayı döndürür.
  ///
  /// Şifreli dosyalarda [promptPassword] ile kullanıcıya sorulur.
  Future<AppFailure?> open(String path, {required PasswordPrompt promptPassword}) async {
    try {
      await ref.read(pdfFileValidatorProvider).ensureReadablePdf(path);
      final source = await _engine.open(path, promptPassword: promptPassword);
      if (!ref.mounted) {
        await _engine.close(source.id);
        return null;
      }

      final previous = state;
      state = EditSession.fromSource(source);
      if (previous != null) _closeSourcesLater(previous);

      // Son açılanlara ekle (yalnızca cihazda saklanır).
      unawaited(
        ref
            .read(recentFilesControllerProvider.notifier)
            .recordOpened(path: source.path, name: source.fileName, pageCount: source.pageCount),
      );
      return null;
    } on AppFailure catch (failure) {
      return failure;
    } catch (error) {
      return OpenFailedFailure(error);
    }
  }

  /// Açık belgeyi kapatır.
  void close() {
    final previous = state;
    if (previous == null) return;
    state = null;
    _closeSourcesLater(previous);
  }

  /// Eski belgeleri, onları gösteren widget'lar ağaçtan kalktıktan SONRA kapat.
  /// Aksi halde görüntüleyici kapatılmış bir belgeyi çizmeye çalışabilir.
  void _closeSourcesLater(EditSession session) {
    final ids = session.sources.keys.toList();
    final engine = _engine;
    void closeAll() {
      for (final id in ids) {
        unawaited(engine.close(id));
      }
    }

    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.idle && !binding.hasScheduledFrame) {
      closeAll();
    } else {
      binding.addPostFrameCallback((_) => closeAll());
    }
  }
}

final documentControllerProvider = NotifierProvider<DocumentController, EditSession?>(DocumentController.new);
