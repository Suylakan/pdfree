import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/history/undo_history.dart';

void main() {
  group('UndoHistory', () {
    test('başlangıçta geri al / yinele yapılamaz', () {
      final h = UndoHistory<int>(0);
      expect(h.present, 0);
      expect(h.canUndo, isFalse);
      expect(h.canRedo, isFalse);
      expect(h.undo(), 0, reason: 'boş geçmişte undo mevcut durumu döndürmeli');
    });

    test('push → undo → redo sırası korunur', () {
      final h = UndoHistory<int>(0)
        ..push(1)
        ..push(2);
      expect(h.undo(), 1);
      expect(h.undo(), 0);
      expect(h.canUndo, isFalse);
      expect(h.redo(), 1);
      expect(h.redo(), 2);
      expect(h.canRedo, isFalse);
    });

    test('yeni push yinele yığınını temizler', () {
      final h = UndoHistory<int>(0)
        ..push(1)
        ..push(2)
        ..undo()
        ..push(3);
      expect(h.present, 3);
      expect(h.canRedo, isFalse);
      expect(h.undo(), 1);
    });

    test('limit aşılınca en eski adım silinir', () {
      final h = UndoHistory<int>(0, limit: 3);
      for (var i = 1; i <= 5; i++) {
        h.push(i);
      }
      expect(h.undoDepth, 3);
      h
        ..undo()
        ..undo()
        ..undo();
      expect(h.present, 2, reason: '0 ve 1 limit nedeniyle düşmeli');
      expect(h.canUndo, isFalse);
    });

    test('aynı nesneyi push etmek geçmişe eklenmez', () {
      final state = [1, 2];
      final h = UndoHistory<List<int>>(state)..push(state);
      expect(h.canUndo, isFalse);
    });

    test('replace geçmişe eklemeden günceller, reset temizler', () {
      final h = UndoHistory<int>(0)
        ..push(1)
        ..replace(5);
      expect(h.present, 5);
      expect(h.undo(), 0);
      h.reset(9);
      expect(h.present, 9);
      expect(h.canUndo || h.canRedo, isFalse);
    });
  });
}
