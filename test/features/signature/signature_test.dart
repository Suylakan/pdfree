import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/features/signature/data/signature_repository.dart';
import 'package:pdfree/features/signature/domain/saved_signature.dart';

void main() {
  final strokes = [
    [const Offset(100, 50), const Offset(150, 80), const Offset(300, 60)],
    [const Offset(120, 90)],
  ];

  test('imza sınır kutusuna göre 0..1 aralığına normalize edilir', () {
    final sig = SavedSignature.fromStrokes(id: 's', strokes: strokes, penWidth: 4, color: 0xFF000000)!;
    final all = sig.strokes.expand((s) => s);
    expect(all.every((p) => p.dx >= 0 && p.dx <= 1 && p.dy >= 0 && p.dy <= 1), isTrue);
    // Genişlik 200+4, yükseklik 40+4
    expect(sig.aspectRatio, closeTo(204 / 44, 1e-9));
    expect(sig.strokeWidthRatio, closeTo(4 / 44, 1e-9));
  });

  test('boş çizim imza üretmez', () {
    expect(SavedSignature.fromStrokes(id: 's', strokes: const [], penWidth: 3, color: 0), isNull);
  });

  test('JSON gidiş-dönüş (4 ondalık hassasiyet)', () {
    final sig = SavedSignature.fromStrokes(id: 'x', strokes: strokes, penWidth: 3, color: 0xFF0D1B6E)!;
    final back = SavedSignature.tryFromJson(sig.toJson())!;
    expect(back.id, 'x');
    expect(back.color, 0xFF0D1B6E);
    expect(back.strokes.length, 2);
    expect(back.strokes.first.first.dx, closeTo(sig.strokes.first.first.dx, 1e-4));
  });

  test('depo: kaydet ve yeniden yükle; bozuk dosya boş liste döner', () async {
    final dir = Directory.systemTemp.createTempSync('pdfree_sig_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final repo = SignatureRepository(() async => dir);
    final sig = SavedSignature.fromStrokes(id: 'a', strokes: strokes, penWidth: 3, color: 1)!;

    await repo.save([sig]);
    expect((await repo.load()).single.id, 'a');

    File('${dir.path}/${SignatureRepository.fileName}').writeAsStringSync('{bozuk');
    expect(await repo.load(), isEmpty);
  });
}
