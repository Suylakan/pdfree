import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/layout/breakpoints.dart';

void main() {
  test('genişliğe göre doğru pencere sınıfı seçilir', () {
    expect(WindowSizeClass.fromWidth(360), WindowSizeClass.compact);
    expect(WindowSizeClass.fromWidth(599.9), WindowSizeClass.compact);
    expect(WindowSizeClass.fromWidth(600), WindowSizeClass.medium);
    expect(WindowSizeClass.fromWidth(839), WindowSizeClass.medium);
    expect(WindowSizeClass.fromWidth(840), WindowSizeClass.expanded);
    expect(WindowSizeClass.fromWidth(1920), WindowSizeClass.expanded);
  });
}
