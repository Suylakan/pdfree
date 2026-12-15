import 'dart:ui';

import 'package:flutter/foundation.dart';

/// PDF form alanı türü (PDFium `FPDF_FORMFIELD_*` karşılıkları).
enum FormFieldKind { unknown, pushButton, checkbox, radio, combo, list, text, signature }

/// Kutu / radyo düğmesinin "işaretsiz" değeri (PDF standardı).
const kFormOff = 'Off';

/// Formdaki TEK bir görsel alan (widget açıklaması).
///
/// Aynı adlı alanın birden çok widget'ı olabilir (ör. radyo grubu ya da her
/// sayfada tekrarlanan "Ad Soyad"); değer alana, işaret durumu widget'a aittir.
@immutable
class FormWidget {
  const FormWidget({
    required this.pageIndex,
    required this.annotIndex,
    required this.name,
    required this.kind,
    required this.rect,
    this.label = '',
    this.value = '',
    this.checked = false,
    this.exportValue = '',
    this.options = const [],
    this.selectedIndex = -1,
    this.flags = 0,
    this.fontSize = 0,
    this.maxLength = 0,
  });

  /// Kaynak belgedeki sayfa sırası (0 tabanlı).
  final int pageIndex;

  /// Sayfadaki açıklama sırası (kaydederken widget'ı yeniden bulmak için).
  final int annotIndex;

  /// Alanın tam adı (ör. "kisi.ad").
  final String name;

  /// Kullanıcıya gösterilecek açıklama (PDF'teki /TU), yoksa boş.
  final String label;
  final FormFieldKind kind;

  /// Döndürülmemiş sayfa uzayında, sol-üst orijinli, punto.
  final Rect rect;

  /// Alanın değeri (metin / seçili seçenek / işaretli kutunun dışa aktarım değeri ya da "Off").
  final String value;

  /// Bu widget işaretli mi? (kutu / radyo)
  final bool checked;

  /// Bu widget işaretlenince alana yazılan değer (kutu / radyo; çoğunlukla "Yes").
  final String exportValue;

  /// Açılır liste / liste seçenekleri (görünen adlarıyla).
  final List<String> options;
  final int selectedIndex;

  /// PDF alan bayrakları (/Ff).
  final int flags;

  /// 0 = otomatik boyut.
  final double fontSize;

  /// Metin alanının en fazla karakter sayısı (/MaxLen). 0 = sınırsız.
  final int maxLength;

  bool get readOnly => flags & 1 != 0;
  bool get required => flags & 2 != 0;
  bool get multiline => kind == FormFieldKind.text && flags & (1 << 12) != 0;
  bool get isPassword => kind == FormFieldKind.text && flags & (1 << 13) != 0;

  /// Çoklu seçimli liste (/Ff bit 22): henüz desteklenmiyor (tek seçim eklemek
  /// eskiyi kaldırmaz; ekranda görülen ile kaydedilen farklı olurdu).
  bool get multiSelect => kind == FormFieldKind.list && flags & (1 << 21) != 0;

  /// Kullanıcının doldurabileceği bir alan mı?
  bool get isFillable =>
      !readOnly &&
      switch (kind) {
        FormFieldKind.text || FormFieldKind.checkbox || FormFieldKind.radio => true,
        FormFieldKind.combo || FormFieldKind.list => options.isNotEmpty && !multiSelect,
        _ => false,
      };

  /// Bu widget, alan değeri [fieldValue] iken işaretli görünür mü?
  bool isOnFor(String fieldValue) => fieldValue != kFormOff && fieldValue == exportValue;
}

/// Bir kaynak belgenin form bilgisi.
class FormInfo {
  FormInfo(this.widgets);

  static final empty = FormInfo(const []);

  final List<FormWidget> widgets;

  bool get hasFillableFields => widgets.any((w) => w.isFillable);

  /// Sayfa sırasına göre widget'lar.
  List<FormWidget> onPage(int pageIndex) => _byPage[pageIndex] ?? const [];

  /// Alan adına göre widget'lar (belge sırasıyla).
  List<FormWidget> byName(String name) => _byName[name] ?? const [];

  /// Alanın dosyadaki (başlangıç) değeri.
  String originalValue(String name) {
    final widgets = byName(name);
    if (widgets.isEmpty) return '';
    final first = widgets.first;
    if (first.kind == FormFieldKind.checkbox || first.kind == FormFieldKind.radio) {
      return widgets.where((w) => w.checked).firstOrNull?.exportValue ?? kFormOff;
    }
    return first.value;
  }

  late final Map<int, List<FormWidget>> _byPage = _group((w) => w.pageIndex);
  late final Map<String, List<FormWidget>> _byName = _group((w) => w.name);

  Map<K, List<FormWidget>> _group<K>(K Function(FormWidget) key) {
    final map = <K, List<FormWidget>>{};
    for (final w in widgets) {
      (map[key(w)] ??= []).add(w);
    }
    return map;
  }
}

/// Kaydederken ana belgedeki bir widget'a uygulanacak değişiklik.
///
/// Sayfa / açıklama sırası, düzenleme yapılmadan ÖNCEKİ ana belgeye göredir.
@immutable
sealed class FormFieldEdit {
  const FormFieldEdit(this.pageIndex, this.annotIndex, {this.relatedWidgets = const []});

  final int pageIndex;
  final int annotIndex;

  /// Aynı alanın TÜM widget'ları (sayfa, açıklama sırası): değer yazılırken hepsinin
  /// sayfası yüklü olmalı ki PDFium her sayfadaki görünümü yeniden üretsin; aynı adla
  /// ayrı ayrı yazılmış (kusurlu) alanlarda /V de hepsine yazılır.
  final List<(int, int)> relatedWidgets;

  /// [relatedWidgets]'ın sayfaları.
  List<int> get relatedPages => ({for (final (page, _) in relatedWidgets) page}.toList()..sort());
}

/// Metin alanının içeriğini değiştir.
final class SetTextEdit extends FormFieldEdit {
  const SetTextEdit(super.pageIndex, super.annotIndex, this.text, {super.relatedWidgets});

  final String text;
}

/// Kutu / radyo widget'ına tıkla (işaret durumunu değiştirir).
final class ToggleEdit extends FormFieldEdit {
  const ToggleEdit(super.pageIndex, super.annotIndex, {required this.wantChecked, super.relatedWidgets});

  /// İstenen son durum (zaten öyleyse dokunulmaz).
  final bool wantChecked;
}

/// Açılır liste / listede [optionIndex] seçeneğini seç.
final class SelectOptionEdit extends FormFieldEdit {
  const SelectOptionEdit(super.pageIndex, super.annotIndex, this.optionIndex, {super.relatedWidgets});

  final int optionIndex;
}

/// Oturumdaki değerleri ([values]: alan adı → değer) kaydedilecek düzenlemelere çevirir.
/// Değişmeyen ve doldurulamayan alanlar atlanır.
List<FormFieldEdit> formEditsFor(FormInfo info, Map<String, String> values) {
  final edits = <FormFieldEdit>[];
  for (final MapEntry(key: name, value: value) in values.entries) {
    final widgets = info.byName(name).where((w) => w.isFillable).toList();
    if (widgets.isEmpty || value == info.originalValue(name)) continue;
    final first = widgets.first;
    final related = [for (final w in info.byName(name)) (w.pageIndex, w.annotIndex)];
    switch (first.kind) {
      case FormFieldKind.text:
        edits.add(SetTextEdit(first.pageIndex, first.annotIndex, value, relatedWidgets: related));
      case FormFieldKind.checkbox || FormFieldKind.radio:
        if (value == kFormOff) {
          // İşaretli olanı kaldır.
          for (final w in widgets.where((w) => w.checked)) {
            edits.add(ToggleEdit(w.pageIndex, w.annotIndex, wantChecked: false, relatedWidgets: related));
          }
        } else {
          final target = widgets.where((w) => w.exportValue == value).firstOrNull;
          if (target != null) {
            edits.add(ToggleEdit(target.pageIndex, target.annotIndex, wantChecked: true, relatedWidgets: related));
          }
        }
      case FormFieldKind.combo || FormFieldKind.list:
        final index = first.options.indexOf(value);
        if (index >= 0) edits.add(SelectOptionEdit(first.pageIndex, first.annotIndex, index, relatedWidgets: related));
      default:
        break;
    }
  }
  return edits;
}
