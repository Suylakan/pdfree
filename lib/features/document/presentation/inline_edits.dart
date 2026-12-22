import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../edit_text/application/text_line_edit.dart';
import '../../forms/application/form_providers.dart';
import '../application/document_controller.dart';

/// Sayfada yerinde açık olan metin alanlarını (satır, form alanı) kapatır ve yazılanı tek
/// geri alma adımı olarak işler. Belgenin bütünüyle ilgili her işten (kaydet, kapat, geri
/// al, sıkıştır, OCR…) önce çağrılır.
void finishInlineEdits(WidgetRef ref) {
  ref.read(formEditingProvider.notifier).stop();
  ref.read(textLineEditProvider.notifier).finish();
  ref.read(documentControllerProvider.notifier).endTransientEdit();
}
