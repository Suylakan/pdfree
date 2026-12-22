import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/pdf/models/page_overlay.dart';
import '../../../core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import '../../../core/pdf/text_lines.dart';
import '../../../core/utils/ids.dart';
import '../../annotate/application/editor_tools.dart';
import '../../document/application/document_controller.dart';
import '../../document/domain/edit_session.dart';

/// Kaynak sayfa anahtarı (aynı kaynak sayfası farklı konumlarda da aynı metne sahiptir).
typedef SourcePageKey = ({String sourceId, int sourceIndex});

/// Bir kaynak sayfanın düzenlenebilir metin satırları (araç açıkken okunur, sonra bırakılır).
final textLinesProvider = FutureProvider.autoDispose.family<List<PdfTextLine>, SourcePageKey>((ref, key) async {
  final objects = await ref.watch(pdfEngineProvider).readTextObjects(key.sourceId, key.sourceIndex);
  return groupTextLines(objects);
});

/// Yerinde açık olan satır düzenleyicisi.
@immutable
class ActiveLineEdit {
  const ActiveLineEdit({
    required this.pageId,
    required this.line,
    required this.overlayId,
    required this.initial,
    required this.cursor,
  });

  final String pageId;
  final PdfTextLine line;

  /// Oturumdaki (var olan ya da yazınca oluşacak) düzenlemenin kimliği.
  final String overlayId;

  /// Düzenleyici açıldığındaki metin; Esc buna döner.
  final String initial;

  /// İmlecin başlangıç konumu.
  final int cursor;
}

/// Yerinde satır düzenleme. Yazılan her harf ANINDA oturuma işlenir (tek geri alma adımı
/// olarak); düzenleyici nasıl kapanırsa kapansın (kaydetme, pencereyi kapatma, sayfayı
/// kaydırma, araç değiştirme) metin kaybolmaz ve "kaydedilmemiş değişiklik" doğru bilinir.
class TextLineEditController extends Notifier<ActiveLineEdit?> {
  int? _cover;

  @override
  ActiveLineEdit? build() {
    ref.listen(editorToolProvider, (_, tool) {
      if (tool != EditorTool.editText) finish();
    });
    // Başka belge / kaydedilip yeniden açılmış belge: eski sayfa kimlikleri geçersiz.
    ref.listen(editSessionProvider, (previous, next) {
      if (previous?.viewId != next?.viewId) state = null;
    });
    return null;
  }

  DocumentController get _document => ref.read(documentControllerProvider.notifier);

  /// [line] için düzenleyici açar. [sampleCover]: önizlemede özgün satırı örtecek zemin
  /// rengini ölçer (sayfayı çizdirir, sürebilir); sonuç gelince işlenir.
  void open(String pageId, PdfTextLine line, {TextEditOverlay? existing, int cursor = 0, Future<int> Function()? sampleCover}) {
    finish();
    _document.beginTransientEdit();
    final edit = ActiveLineEdit(
      pageId: pageId,
      line: line,
      overlayId: existing?.id ?? newId('t'),
      initial: existing?.text ?? line.text,
      cursor: cursor,
    );
    _cover = existing?.coverColor;
    state = edit;
    if (existing == null) _sample(edit, sampleCover);
  }

  void change(String text) {
    if (state case final edit?) _write(edit, text);
  }

  /// Düzenleyiciyi kapatır; yazılan metin tek geri alma adımı olur.
  void finish() {
    if (state == null) return;
    state = null;
    _document.endTransientEdit();
  }

  /// Vazgeçer: satır, düzenleyici açılmadan önceki hâline döner.
  void cancel() {
    final edit = state;
    if (edit == null) return;
    _write(edit, edit.initial);
    finish();
  }

  /// Tek seferde uygular (pencerede düzenlenen, ekranda yatay olmayan satırlar).
  void apply(String pageId, PdfTextLine line, String text, {TextEditOverlay? existing, Future<int> Function()? sampleCover}) {
    open(pageId, line, existing: existing, sampleCover: sampleCover);
    change(text);
    finish();
  }

  void _write(ActiveLineEdit edit, String text) {
    // Başlangıca dönüldüyse geçmişte boş bir adım kalmasın.
    if (text == edit.initial) _document.cancelTransientEdit();
    final current = _overlayOf(_document.session, edit);
    final wanted = text == edit.line.text ? null : text;
    if (current?.text == wanted) return;
    _document.updateTransient(
      (s) => wanted == null
          ? s.removeOverlay(edit.pageId, edit.overlayId)
          : s.upsertOverlay(
              edit.pageId,
              TextEditOverlay(id: edit.overlayId, line: edit.line, text: wanted, coverColor: _cover ?? 0xFFFFFFFF),
            ),
    );
  }

  static TextEditOverlay? _overlayOf(EditSession? session, ActiveLineEdit edit) =>
      session?.pageById(edit.pageId)?.overlays.whereType<TextEditOverlay>().where((o) => o.id == edit.overlayId).firstOrNull;

  Future<void> _sample(ActiveLineEdit edit, Future<int> Function()? sampleCover) async {
    if (sampleCover == null) return;
    final document = _document;
    final color = await sampleCover();
    if (!ref.mounted) return;
    if (identical(state, edit)) _cover = color;
    // Bu arada yazılmışsa (düzenleyici kapanmış da olabilir) yalnızca örtü rengi güncellenir.
    document.amend((s) {
      final overlay = _overlayOf(s, edit);
      return overlay == null || overlay.coverColor == color
          ? s
          : s.upsertOverlay(edit.pageId, overlay.withCover(color));
    });
  }
}

final textLineEditProvider = NotifierProvider<TextLineEditController, ActiveLineEdit?>(TextLineEditController.new);
