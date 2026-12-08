import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/features/compress/application/compression_outcome.dart';

void main() {
  CompressionOutcome outcome(int before, int after) => CompressionOutcome(before: before, after: after);

  group('savedPercent (küçülme yüzdesi)', () {
    test('aşağı yuvarlanır', () {
      expect(outcome(1000, 500).savedPercent, 50);
      expect(outcome(1000, 333).savedPercent, 66);
      expect(outcome(1000, 969).savedPercent, 3);
      expect(outcome(3000000, 1).savedPercent, 99);
      expect(outcome(1000, 0).savedPercent, 100);
    });

    test('büyüme, eşitlik ve boş dosya: 0', () {
      expect(outcome(1000, 1000).savedPercent, 0);
      expect(outcome(1000, 1500).savedPercent, 0);
      expect(outcome(0, 0).savedPercent, 0);
      expect(outcome(0, 10).savedPercent, 0);
    });

    test('çok büyük dosyalarda taşma olmaz', () {
      expect(outcome(8 * 1024 * 1024 * 1024, 2 * 1024 * 1024 * 1024).savedPercent, 75);
    });
  });

  group('isWorthwhile (en az %3 küçülme)', () {
    test('eşik', () {
      expect(outcome(1000, 969).isWorthwhile, isTrue);
      expect(outcome(1000, 970).isWorthwhile, isFalse);
      expect(outcome(1000, 990).isWorthwhile, isFalse);
      expect(outcome(1000, 1000).isWorthwhile, isFalse);
      expect(outcome(1000, 2000).isWorthwhile, isFalse);
      expect(outcome(0, 0).isWorthwhile, isFalse);
      expect(outcome(1000, 100).isWorthwhile, isTrue);
    });
  });
}
