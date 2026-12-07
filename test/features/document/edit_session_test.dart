import 'package:flutter_test/flutter_test.dart';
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

void main() {
  group('EditSession', () {
    test('tek kaynaktan oturum, sayfaları orijinal sırayla içerir', () {
      final session = EditSession.fromSource(_source);
      expect(session.pageCount, 4);
      expect(session.pages.map((p) => p.sourceIndex), [0, 1, 2, 3]);
      expect(session.pages.every((p) => p.sourceId == 's1' && p.quarterTurns == 0), isTrue);
      expect(session.primary, _source);
      expect(session.isUnmodified, isTrue);
    });

    test('liste ve harita dışarıdan değiştirilemez (immutable)', () {
      final session = EditSession.fromSource(_source);
      expect(() => session.pages.removeAt(0), throwsUnsupportedError);
      expect(() => session.sources.clear(), throwsUnsupportedError);
    });

    test('sayfa sırası değişince isUnmodified false olur', () {
      final s = EditSession.fromSource(_source);
      final reordered = EditSession(
        sources: s.sources,
        pages: [s.pages[1], s.pages[0], ...s.pages.skip(2)],
        primarySourceId: s.primarySourceId,
      );
      expect(reordered.isUnmodified, isFalse);
    });
  });

  group('PageRef', () {
    test('döndürme 4 adımda başa döner', () {
      var ref = const PageRef(sourceId: 's', sourceIndex: 0);
      for (var i = 0; i < 4; i++) {
        ref = ref.rotatedClockwise();
      }
      expect(ref.quarterTurns, 0);
      expect(const PageRef(sourceId: 's', sourceIndex: 0).rotatedCounterClockwise().quarterTurns, 3);
    });

    test('değer eşitliği', () {
      expect(
        const PageRef(sourceId: 's', sourceIndex: 2, quarterTurns: 1),
        const PageRef(sourceId: 's', sourceIndex: 2, quarterTurns: 1),
      );
    });
  });
}
