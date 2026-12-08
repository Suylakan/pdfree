import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/models/page_overlay.dart';
import 'package:pdfree/core/pdf/models/source_document.dart';
import 'package:pdfree/features/document/domain/edit_session.dart';
import 'package:pdfree/features/document/domain/page_ref.dart';

const _source = SourceDocument(
  id: 's1',
  path: '/belge.pdf',
  fileName: 'belge.pdf',
  pageCount: 4,
  isEncrypted: false,
  fileSize: 1024,
);

const _other = SourceDocument(
  id: 's2',
  path: '/ek.pdf',
  fileName: 'ek.pdf',
  pageCount: 2,
  isEncrypted: false,
  fileSize: 512,
);

const _ink = InkOverlay(
  id: 'o1',
  strokes: [
    [Offset(1, 1), Offset(5, 5)],
  ],
  color: 0xFF000000,
  width: 2,
);

List<int> _order(EditSession s) => s.pages.map((p) => p.sourceIndex).toList();

void main() {
  late EditSession session;
  setUp(() => session = EditSession.fromSource(_source));

  group('oluşturma', () {
    test('tek kaynaktan oturum, sayfaları orijinal sırayla içerir', () {
      expect(session.pageCount, 4);
      expect(_order(session), [0, 1, 2, 3]);
      expect(session.pages.map((p) => p.id).toSet(), hasLength(4), reason: 'sayfa kimlikleri benzersiz');
      expect(session.isUnmodified, isTrue);
    });

    test('liste ve harita dışarıdan değiştirilemez (immutable)', () {
      expect(() => session.pages.removeAt(0), throwsUnsupportedError);
      expect(() => session.sources.clear(), throwsUnsupportedError);
    });
  });

  group('sayfa işlemleri', () {
    test('silme seçili sayfaları kaldırır, son sayfa silinemez', () {
      final ids = {session.pages[1].id, session.pages[3].id};
      final deleted = session.deletePages(ids);
      expect(_order(deleted), [0, 2]);
      expect(deleted.isUnmodified, isFalse);

      final all = session.pages.map((p) => p.id).toSet();
      expect(identical(session.deletePages(all), session), isTrue, reason: 'tümü silinemez');
    });

    test('döndürme 90° adımlarla ve modulo 4 çalışır', () {
      final id = session.pages[0].id;
      expect(session.rotatePages({id}, 1).pages[0].quarterTurns, 1);
      expect(session.rotatePages({id}, -1).pages[0].quarterTurns, 3);
      expect(identical(session.rotatePages({id}, 4), session), isTrue);
    });

    test('taşıma: tek sayfa ve sırası korunan çoklu seçim', () {
      final p = session.pages;
      expect(_order(session.movePages({p[0].id}, 4)), [1, 2, 3, 0]);
      expect(_order(session.movePages({p[3].id}, 0)), [3, 0, 1, 2]);
      // 0 ve 2'yi 3'ün sonrasına taşı → 1, 3, 0, 2
      expect(_order(session.movePages({p[0].id, p[2].id}, 4)), [1, 3, 0, 2]);
      expect(identical(session.movePages({p[1].id}, 1), session), isTrue, reason: 'yer değişmiyorsa aynı oturum');
    });

    test('birleştirme: başka kaynağın sayfaları istenen konuma eklenir', () {
      final merged = session.insertSource(_other, index: 1);
      expect(merged.pageCount, 6);
      expect(merged.pages.map((p) => p.sourceId), ['s1', 's2', 's2', 's1', 's1', 's1']);
      expect(merged.sources.keys, containsAll(['s1', 's2']));
    });

    test('kullanılmayan kaynaklar tespit edilir', () {
      final merged = session.insertSource(_other);
      final otherIds = merged.pages.where((p) => p.sourceId == 's2').map((p) => p.id).toSet();
      expect(merged.deletePages(otherIds).unusedSourceIds, {'s2'});
    });
  });

  group('içerik işlemleri', () {
    test('ekle, güncelle, sil; sayfa taşınınca içerik de taşınır', () {
      final pageId = session.pages[0].id;
      var s = session.upsertOverlay(pageId, _ink);
      expect(s.pages[0].overlays.single.id, 'o1');
      expect(s.isUnmodified, isFalse);

      s = s.upsertOverlay(pageId, _ink.translate(const Offset(10, 0)));
      expect(s.pages[0].overlays, hasLength(1), reason: 'aynı kimlik güncellenir');
      expect((s.pages[0].overlays.single as InkOverlay).strokes.first.first, const Offset(11, 1));

      s = s.movePages({pageId}, 4);
      expect(s.pages.last.overlays.single.id, 'o1');

      s = s.removeOverlay(pageId, 'o1');
      expect(s.pages.last.overlays, isEmpty);

      expect(identical(s.removeOverlay(pageId, 'o1'), s), isTrue, reason: 'olmayan içerik: oturum değişmez');
      expect(identical(s.removeOverlay('yok', 'o1'), s), isTrue);
    });

    test('kaynakları yeniden eşleme düzenlemeleri korur', () {
      final pageId = session.pages[2].id;
      final edited = session.rotatePages({pageId}, 1).upsertOverlay(pageId, _ink);
      const reopened = SourceDocument(
        id: 's9',
        path: '/belge.pdf',
        fileName: 'belge.pdf',
        pageCount: 4,
        isEncrypted: false,
        fileSize: 1024,
      );
      final remapped = edited.remapSources({'s1': reopened}, viewId: 'view-s9');
      expect(remapped.primarySourceId, 's9');
      expect(remapped.pages.every((p) => p.sourceId == 's9'), isTrue);
      expect(remapped.pages[2].quarterTurns, 1);
      expect(remapped.pages[2].overlays.single.id, 'o1');
      expect(remapped.pages[2].id, pageId, reason: 'sayfa kimliği korunur');
    });
  });

  group('PageRef', () {
    test('döndürme 4 adımda başa döner', () {
      var ref = const PageRef(id: 'p', sourceId: 's', sourceIndex: 0);
      for (var i = 0; i < 4; i++) {
        ref = ref.rotatedBy(1);
      }
      expect(ref.quarterTurns, 0);
      expect(const PageRef(id: 'p', sourceId: 's', sourceIndex: 0).rotatedBy(-1).quarterTurns, 3);
    });
  });
}
