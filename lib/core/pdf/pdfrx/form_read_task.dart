import 'dart:ffi' as ffi;
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:pdfium_flutter/pdfium_flutter.dart';
import 'package:pdfrx/pdfrx.dart' show BackgroundWorkerTask;

import '../models/form_field.dart';
import 'native_util.dart';

/// `computeCooperativeTask` fabrikası.
BackgroundWorkerTask<List<FormWidget>> createFormReadTask(NativeSource source, int? _) => FormReadTask(source);

/// Belgedeki form alanlarını okur. Belge, ekrandaki kopyadan BAĞIMSIZ olarak
/// diskten açılır ve kendi form motoruyla incelenir (her adımda birkaç sayfa).
class FormReadTask extends BackgroundWorkerTask<List<FormWidget>> {
  FormReadTask(this.source);

  final NativeSource source;
  final List<FormWidget> _widgets = [];

  FPDF_DOCUMENT? _doc;
  FPDF_FORMHANDLE? _form;
  ffi.Pointer<FPDF_FORMFILLINFO>? _info;
  int _pageCount = 0;
  int _nextPage = -1; // -1 = henüz açılmadı

  /// Bir adımda incelenecek sayfa sayısı.
  static const _pagesPerStep = 8;

  @override
  List<FormWidget> get result => _widgets;

  @override
  bool run() {
    if (_nextPage < 0) return _open();
    final end = (_nextPage + _pagesPerStep).clamp(0, _pageCount);
    for (; _nextPage < end; _nextPage++) {
      _readPage(_nextPage);
    }
    return _nextPage >= _pageCount;
  }

  /// Belgeyi açar. Form yoksa hemen biter (sayfalar hiç yüklenmez).
  bool _open() {
    _nextPage = 0;
    final doc = loadNativeDocument(source);
    if (doc == null) return true;
    _doc = doc;
    // Karma (AcroForm + XFA) formlar XFA_FOREGROUND döner: AcroForm alanları yine
    // doldurulur (kaydederken eski XFA atılır). Form yoksa sayfalar hiç yüklenmez.
    if (pdfium.FPDF_GetFormType(doc) == FORMTYPE_NONE) return true;
    final info = calloc<FPDF_FORMFILLINFO>();
    info.ref.version = 1;
    _info = info;
    final form = pdfium.FPDFDOC_InitFormFillEnvironment(doc, info);
    if (form == ffi.nullptr) return true;
    _form = form;
    _pageCount = pdfium.FPDF_GetPageCount(doc);
    return _pageCount == 0;
  }

  void _readPage(int pageIndex) {
    final doc = _doc!;
    final form = _form!;
    final page = pdfium.FPDF_LoadPage(doc, pageIndex);
    if (page == ffi.nullptr) return;
    pdfium.FORM_OnAfterLoadPage(page, form);
    final box = calloc<FS_RECTF>();
    final rect = calloc<FS_RECTF>();
    final size = calloc<ffi.Float>();
    try {
      pdfium.FPDF_GetPageBoundingBox(page, box);
      final left = box.ref.left;
      final top = box.ref.top;
      final count = pdfium.FPDFPage_GetAnnotCount(page);
      for (var i = 0; i < count; i++) {
        final annot = pdfium.FPDFPage_GetAnnot(page, i);
        if (annot == ffi.nullptr) continue;
        try {
          if (pdfium.FPDFAnnot_GetSubtype(annot) != FPDF_ANNOT_WIDGET) continue;
          final type = pdfium.FPDFAnnot_GetFormFieldType(form, annot);
          if (type <= 0 || type >= FormFieldKind.values.length) continue;
          // Gizli widget'lar gösterilmez.
          if (pdfium.FPDFAnnot_GetFlags(annot) & (FPDF_ANNOT_FLAG_HIDDEN | FPDF_ANNOT_FLAG_INVISIBLE) != 0) continue;
          if (pdfium.FPDFAnnot_GetRect(annot, rect) == 0) continue;
          final r = rect.ref;
          // PDF kullanıcı uzayı (sol-alt) → sayfa uzayı (sol-üst), işaretleme katmanıyla aynı dönüşüm.
          final pageRect = Rect.fromLTRB(
            r.left - left,
            top - (r.top > r.bottom ? r.top : r.bottom),
            r.right - left,
            top - (r.top > r.bottom ? r.bottom : r.top),
          );
          final kind = FormFieldKind.values[type];
          final options = <String>[];
          var selected = -1;
          if (kind == FormFieldKind.combo || kind == FormFieldKind.list) {
            final n = pdfium.FPDFAnnot_GetOptionCount(form, annot);
            for (var k = 0; k < n; k++) {
              options.add(readWide((b, l) => pdfium.FPDFAnnot_GetOptionLabel(form, annot, k, b, l)));
              if (selected < 0 && pdfium.FPDFAnnot_IsOptionSelected(form, annot, k) != 0) selected = k;
            }
          }
          final hasSize = pdfium.FPDFAnnot_GetFontSize(form, annot, size) != 0;
          final isToggle = kind == FormFieldKind.checkbox || kind == FormFieldKind.radio;
          var value = readWide((b, l) => pdfium.FPDFAnnot_GetFormFieldValue(form, annot, b, l));
          if ((kind == FormFieldKind.combo || kind == FormFieldKind.list) && selected >= 0) value = options[selected];
          _widgets.add(
            FormWidget(
              pageIndex: pageIndex,
              annotIndex: i,
              name: readWide((b, l) => pdfium.FPDFAnnot_GetFormFieldName(form, annot, b, l)),
              label: readWide((b, l) => pdfium.FPDFAnnot_GetFormFieldAlternateName(form, annot, b, l)),
              kind: kind,
              rect: pageRect,
              value: value,
              checked: isToggle && pdfium.FPDFAnnot_IsChecked(form, annot) != 0,
              exportValue: isToggle
                  ? readWide((b, l) => pdfium.FPDFAnnot_GetFormFieldExportValue(form, annot, b, l))
                  : '',
              options: options,
              selectedIndex: selected,
              flags: pdfium.FPDFAnnot_GetFormFieldFlags(form, annot),
              fontSize: hasSize ? size.value : 0,
              maxLength: kind == FormFieldKind.text ? _maxLength(annot, size) : 0,
            ),
          );
        } finally {
          pdfium.FPDFPage_CloseAnnot(annot);
        }
      }
    } finally {
      calloc.free(box);
      calloc.free(rect);
      calloc.free(size);
      pdfium.FORM_OnBeforeClosePage(page, form);
      pdfium.FPDF_ClosePage(page);
    }
  }

  /// /MaxLen: widget'ta yoksa (çocuk widget) ebeveyn alanda aranır. 0 = sınırsız.
  int _maxLength(FPDF_ANNOTATION annot, ffi.Pointer<ffi.Float> value) {
    final key = 'MaxLen'.toNativeUtf8();
    try {
      if (pdfium.FPDFAnnot_GetNumberValue(annot, key.cast(), value) != 0) return value.value.round();
      final parentKey = 'Parent'.toNativeUtf8();
      final parent = pdfium.FPDFAnnot_GetLinkedAnnot(annot, parentKey.cast());
      calloc.free(parentKey);
      if (parent == ffi.nullptr) return 0;
      try {
        return pdfium.FPDFAnnot_GetNumberValue(parent, key.cast(), value) != 0 ? value.value.round() : 0;
      } finally {
        pdfium.FPDFPage_CloseAnnot(parent);
      }
    } finally {
      calloc.free(key);
    }
  }

  @override
  void dispose() {
    final form = _form;
    if (form != null) pdfium.FPDFDOC_ExitFormFillEnvironment(form);
    _form = null;
    final info = _info;
    if (info != null) calloc.free(info);
    _info = null;
    final doc = _doc;
    if (doc != null) pdfium.FPDF_CloseDocument(doc);
    _doc = null;
  }
}
