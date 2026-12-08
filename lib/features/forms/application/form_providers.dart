import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/pdf/models/form_field.dart';
import '../../../core/pdf/pdfrx/pdfrx_pdf_engine.dart';

/// Bir kaynak belgenin form alanları (kaynak kimliğine göre; her açılış yeni kimliktir).
///
/// Alanlar belgeden bağımsız bir kopyada, PDFium'un arka plan isolate'inde okunur.
final formInfoProvider = FutureProvider.autoDispose.family<FormInfo, String>((ref, sourceId) async {
  try {
    return await ref.read(pdfEngineProvider).readForm(sourceId);
  } catch (_) {
    // Form okunamazsa belge yine görüntülenir; yalnızca doldurma kapalı olur.
    return FormInfo.empty;
  }
});

/// Doldurulabilir alanlar vurgulansın mı? (Acrobat'taki "alanları vurgula")
class FormHighlightController extends Notifier<bool> {
  @override
  bool build() => true;

  void toggle() => state = !state;
}

final formHighlightProvider = NotifierProvider<FormHighlightController, bool>(FormHighlightController.new);

/// Yerinde düzenlenen metin alanı: hangi sayfadaki hangi widget.
@immutable
class FormFieldKey {
  const FormFieldKey(this.pageId, this.annotIndex);

  /// Oturumdaki sayfa kimliği (sayfa taşınsa da değişmez).
  final String pageId;
  final int annotIndex;

  @override
  bool operator ==(Object other) => other is FormFieldKey && other.pageId == pageId && other.annotIndex == annotIndex;

  @override
  int get hashCode => Object.hash(pageId, annotIndex);
}

class FormEditingController extends Notifier<FormFieldKey?> {
  @override
  FormFieldKey? build() => null;

  void edit(FormFieldKey key) => state = key;

  void stop() => state = null;

  /// Yalnızca hâlâ [key] düzenleniyorsa durdurur.
  void stopIf(FormFieldKey key) {
    if (state == key) state = null;
  }
}

final formEditingProvider = NotifierProvider<FormEditingController, FormFieldKey?>(FormEditingController.new);
