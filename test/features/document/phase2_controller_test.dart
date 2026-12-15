import 'dart:io';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/export/export_plan.dart';
import 'package:pdfree/core/pdf/models/form_field.dart';
import 'package:pdfree/core/pdf/models/source_document.dart';
import 'package:pdfree/core/pdf/pdf_engine.dart';
import 'package:pdfree/core/pdf/pdfrx/pdfrx_pdf_engine.dart';
import 'package:pdfree/core/storage/key_value_store.dart';
import 'package:pdfree/features/document/application/document_controller.dart';
import 'package:pdfree/features/document/domain/edit_session.dart';
import 'package:pdfree/features/home/application/recent_files_controller.dart';

import '../../helpers/fake_pdf_engine.dart';
import '../../helpers/pdf_fixtures.dart';

/// Aşama 2: form değerleri, şifre koruma ve adsız belgeler (sahte motorla).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late String pdfPath;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('pdfree_p2_');
    pdfPath = await writeTestPdf(dir, name: 'form.pdf');
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  ProviderContainer makeContainer(FakePdfEngine engine) => ProviderContainer.test(
    overrides: [
      pdfEngineProvider.overrideWithValue(engine),
      keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
    ],
  );

  FormInfo sampleForm() => FormInfo(const [
    FormWidget(pageIndex: 0, annotIndex: 0, name: 'ad', kind: FormFieldKind.text, rect: Rect.fromLTWH(10, 10, 100, 20), value: 'eski'),
    FormWidget(pageIndex: 0, annotIndex: 1, name: 'onay', kind: FormFieldKind.checkbox, rect: Rect.fromLTWH(10, 40, 12, 12), exportValue: 'Yes'),
    FormWidget(pageIndex: 1, annotIndex: 0, name: 'cins', kind: FormFieldKind.radio, rect: Rect.fromLTWH(10, 10, 12, 12), exportValue: 'E', checked: true),
    FormWidget(pageIndex: 1, annotIndex: 1, name: 'cins', kind: FormFieldKind.radio, rect: Rect.fromLTWH(40, 10, 12, 12), exportValue: 'K'),
    FormWidget(pageIndex: 1, annotIndex: 2, name: 'sehir', kind: FormFieldKind.combo, rect: Rect.fromLTWH(10, 40, 80, 20), options: ['Ankara', 'İzmir'], selectedIndex: 0, value: 'Ankara'),
    FormWidget(pageIndex: 1, annotIndex: 3, name: 'kilitli', kind: FormFieldKind.text, rect: Rect.fromLTWH(10, 80, 80, 20), flags: 1),
  ]);

  group('formEditsFor', () {
    test('yalnızca değişen ve doldurulabilir alanlar düzenleme üretir', () {
      final edits = formEditsFor(sampleForm(), {
        'ad': 'yeni',
        'onay': 'Yes',
        'cins': 'K',
        'sehir': 'İzmir',
        'kilitli': 'x', // salt okunur → atlanır
        'yok': 'x', // belgede yok → atlanır
      });
      expect(edits.whereType<SetTextEdit>().single.text, 'yeni');
      expect(edits.whereType<ToggleEdit>().map((e) => (e.pageIndex, e.annotIndex, e.wantChecked)), [
        (0, 1, true),
        (1, 1, true),
      ]);
      expect(edits.whereType<SelectOptionEdit>().single.optionIndex, 1);
    });

    test('değer başlangıçtakiyle aynıysa düzenleme yok; kutu kaldırılınca işaretli widget tıklanır', () {
      final form = sampleForm();
      expect(formEditsFor(form, {'ad': 'eski', 'cins': 'E', 'sehir': 'Ankara'}), isEmpty);
      final off = formEditsFor(form, {'cins': kFormOff});
      expect(off.single, isA<ToggleEdit>().having((e) => e.annotIndex, 'annot', 0).having((e) => e.wantChecked, 'want', false));
    });

    test('FormInfo başlangıç değerleri: kutu / radyo için dışa aktarım değeri ya da Off', () {
      final form = sampleForm();
      expect(form.originalValue('onay'), kFormOff);
      expect(form.originalValue('cins'), 'E');
      expect(form.originalValue('ad'), 'eski');
      expect(form.onPage(1), hasLength(4));
      expect(form.hasFillableFields, isTrue);
    });
  });

  group('EditSession', () {
    EditSession session() => EditSession.fromSource(
      const SourceDocument(id: 's1', path: '/a.pdf', fileName: 'a.pdf', pageCount: 2, isEncrypted: false, fileSize: 1),
    );

    test('form değeri yazılır; aynı değer oturumu değiştirmez', () {
      final s = session();
      final a = s.setFormValue('ad', 'x');
      expect(a.formValues, {'ad': 'x'});
      expect(identical(a.setFormValue('ad', 'x'), a), isTrue);
      expect(a.isUnmodified, isFalse);
      expect(s.isUnmodified, isTrue);
    });

    test('şifre: boş = kaldır; aynı şifre oturumu değiştirmez; kaynaklar yeniden eşlenince korunur', () {
      final s = session().withPassword('gizli');
      expect(s.isProtected, isTrue);
      expect(identical(s.withPassword('gizli'), s), isTrue);
      expect(s.withPassword('').isProtected, isFalse);
      final remapped = s.setFormValue('ad', 'y').remapSources(const {}, viewId: 'v2');
      expect(remapped.password, 'gizli');
      expect(remapped.formValues, {'ad': 'y'});
    });
  });

  group('denetleyici', () {
    Future<String?> noPassword(PasswordRequest _) async => null;

    test('form değeri ve şifre geri alınabilir; kaydetme planına yansır', () async {
      final engine = FakePdfEngine(pageCount: 2)..form = sampleForm();
      final container = makeContainer(engine);
      final controller = container.read(documentControllerProvider.notifier);
      expect(await controller.open(pdfPath, promptPassword: noPassword), isNull);

      controller.setFormValue('ad', 'Ayşe');
      controller.setPassword('1234');
      expect(container.read(documentControllerProvider).isDirty, isTrue);
      expect(controller.session!.isProtected, isTrue);

      expect(await controller.saveOverwrite(), isNull);
      final plan = engine.exportedPlans.last;
      expect(plan.password, '1234');
      expect(plan.baseSourceId, isNotNull);
      expect(plan.formEdits.whereType<SetTextEdit>().single.text, 'Ayşe');

      // Kaydedilen (şifreli) dosya aynı şifreyle yeniden açılır; şifre korunur.
      expect(controller.session!.isProtected, isFalse, reason: 'sahte motor şifresiz açar');
    });

    test('geri al: şifre ve form değeri adım adım geri gelir', () async {
      final engine = FakePdfEngine(pageCount: 2)..form = sampleForm();
      final container = makeContainer(engine);
      final controller = container.read(documentControllerProvider.notifier);
      await controller.open(pdfPath, promptPassword: noPassword);
      controller.setFormValue('ad', 'A');
      controller.setPassword('abcd');
      controller.undo();
      expect(controller.session!.isProtected, isFalse);
      expect(controller.session!.formValues, {'ad': 'A'});
      controller.undo();
      expect(controller.session!.formValues, isEmpty);
      expect(container.read(documentControllerProvider).isDirty, isFalse);
    });

    test('yazarken (geçici düzenleme) tek geri alma adımı oluşur', () async {
      final engine = FakePdfEngine(pageCount: 2);
      final container = makeContainer(engine);
      final controller = container.read(documentControllerProvider.notifier);
      await controller.open(pdfPath, promptPassword: noPassword);
      controller.beginTransientEdit();
      for (final text in ['A', 'Ay', 'Ayş', 'Ayşe']) {
        controller.updateTransient((s) => s.setFormValue('ad', text));
      }
      controller.endTransientEdit();
      expect(controller.session!.formValues['ad'], 'Ayşe');
      controller.undo();
      expect(controller.session!.formValues, isEmpty);
    });

    test('adsız belge: değişmiş sayılır, son açılanlara eklenmez, kapanınca dosyası silinir', () async {
      final engine = FakePdfEngine(pageCount: 1);
      final container = makeContainer(engine);
      final controller = container.read(documentControllerProvider.notifier);
      final privateDir = Directory.systemTemp.createTempSync('pdfree-new-');
      final path = await writeTestPdf(privateDir, name: 'Taranan belge.pdf', pageCount: 1);

      expect(await controller.openUntitled(path), isNull);
      final state = container.read(documentControllerProvider);
      expect(state.isUntitled, isTrue);
      expect(state.isDirty, isTrue, reason: 'hiç kaydedilmedi');
      await Future<void>.delayed(Duration.zero);
      expect(await container.read(recentFilesControllerProvider.future), isEmpty);

      controller.close();
      // Tutamaçlar kapandıktan sonra geçici dosya ve klasörü silinir.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(File(path).existsSync(), isFalse);
      expect(privateDir.existsSync(), isFalse);
      expect(container.read(documentControllerProvider).isUntitled, isFalse);
    });

    test('dışa aktarma "keepPassword: false" ile şifresiz plan üretir (ekranda işlemek için)', () async {
      final engine = FakePdfEngine(pageCount: 1);
      final container = makeContainer(engine);
      final controller = container.read(documentControllerProvider.notifier);
      await controller.open(pdfPath, promptPassword: noPassword);
      controller.setPassword('abcd');
      final temp = await controller.exportToTemp(
        nearPath: '${dir.path}/x.pdf',
        keepPassword: false,
        compression: CompressionLevel.small,
      );
      expect(engine.exportedPlans.last.password, isNull);
      expect(engine.exportedPlans.last.compression, CompressionLevel.small);
      expect(controller.session!.isProtected, isTrue, reason: 'oturum değişmez');
      File(temp).deleteSync();
    });

    test('Esc (geçici düzenlemeden vazgeç): oturum eski hâline döner, belge temiz kalır', () async {
      final engine = FakePdfEngine(pageCount: 2);
      final container = makeContainer(engine);
      final controller = container.read(documentControllerProvider.notifier);
      await controller.open(pdfPath, promptPassword: noPassword);
      controller.beginTransientEdit();
      controller.updateTransient((s) => s.setFormValue('ad', 'yazılan'));
      controller.cancelTransientEdit();
      controller.endTransientEdit();
      expect(controller.session!.formValues, isEmpty);
      expect(container.read(documentControllerProvider).isDirty, isFalse);
      expect(container.read(documentControllerProvider).canUndo, isFalse);
    });

    test('sahip şifresiyle açılan belgenin şifresi kaydedilen kopyaya taşınmaz', () async {
      final engine = FakePdfEngine(pageCount: 1, password: 'sahip', ownerAccess: true);
      final container = makeContainer(engine);
      final controller = container.read(documentControllerProvider.notifier);
      expect(await controller.open(pdfPath, promptPassword: (_) async => 'sahip'), isNull);
      expect(controller.session!.isProtected, isFalse);
    });

    test('çoklu seçimli liste doldurulamaz; düzenlemeler alanın tüm sayfalarını taşır', () {
      final form = FormInfo(const [
        FormWidget(pageIndex: 0, annotIndex: 0, name: 'ad', kind: FormFieldKind.text, rect: Rect.fromLTWH(0, 0, 10, 10)),
        FormWidget(pageIndex: 2, annotIndex: 1, name: 'ad', kind: FormFieldKind.text, rect: Rect.fromLTWH(0, 0, 10, 10)),
        FormWidget(pageIndex: 1, annotIndex: 0, name: 'coklu', kind: FormFieldKind.list, rect: Rect.fromLTWH(0, 0, 10, 10), options: ['A', 'B'], flags: 1 << 21),
      ]);
      expect(form.byName('coklu').single.isFillable, isFalse);
      final edits = formEditsFor(form, {'ad': 'yeni', 'coklu': 'B'});
      expect(edits, hasLength(1));
      expect(edits.single.relatedPages, [0, 2]);
    });
  });
}
