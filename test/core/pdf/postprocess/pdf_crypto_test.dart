import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_crypto.dart';
import 'package:pdfree/core/pdf/postprocess/pdf_objects.dart';

Uint8List _sub(Uint8List b, int start, int end) => Uint8List.fromList(b.sublist(start, end));

void main() {
  group('Algoritma 2.B (R6)', () {
    test('belirlenimci, 32 bayt, girdiye duyarlı', () {
      final pw = passwordBytes('gizli');
      final salt = Uint8List.fromList(List.generate(8, (i) => i));
      final a = hashR6(pw, salt, Uint8List(0));
      final b = hashR6(pw, salt, Uint8List(0));
      expect(a.length, 32);
      expect(a, b);
      expect(hashR6(passwordBytes('gizlı'), salt, Uint8List(0)), isNot(a));
      expect(hashR6(pw, Uint8List.fromList(List.generate(8, (i) => i + 1)), Uint8List(0)), isNot(a));
      expect(hashR6(pw, salt, Uint8List(48)), isNot(a));
    });

    test('şifre UTF-8 ve en çok 127 bayt', () {
      expect(passwordBytes('ğ'), [0xC4, 0x9F]);
      expect(passwordBytes('x' * 300).length, 127);
      expect(passwordBytes(''), isEmpty);
    });
  });

  group('şifreleme sözlüğü (algoritma 8, 9, 10)', () {
    const password = 'Şifre-123 ğüşıöç';
    final enc = PdfEncryptor.create(password, random: Random(7));
    final pw = passwordBytes(password);

    test('boyutlar', () {
      expect(enc.fileKey.length, 32);
      expect(enc.u.length, 48);
      expect(enc.o.length, 48);
      expect(enc.ue.length, 32);
      expect(enc.oe.length, 32);
      expect(enc.perms.length, 16);
    });

    test('/U kullanıcı şifresini doğrular, /UE dosya anahtarını verir', () {
      expect(hashR6(pw, _sub(enc.u, 32, 40), Uint8List(0)), _sub(enc.u, 0, 32));
      expect(hashR6(passwordBytes('yanlış'), _sub(enc.u, 32, 40), Uint8List(0)), isNot(_sub(enc.u, 0, 32)));
      final key = hashR6(pw, _sub(enc.u, 40, 48), Uint8List(0));
      expect(aes256CbcNoPad(key, enc.ue, encrypt: false), enc.fileKey);
    });

    test('/O sahip şifresini (= kullanıcı şifresi) doğrular, /OE dosya anahtarını verir', () {
      expect(hashR6(pw, _sub(enc.o, 32, 40), enc.u), _sub(enc.o, 0, 32));
      final key = hashR6(pw, _sub(enc.o, 40, 48), enc.u);
      expect(aes256CbcNoPad(key, enc.oe, encrypt: false), enc.fileKey);
    });

    test('/Perms dosya anahtarıyla çözülür: P, 0xFFFFFFFF, T, adb', () {
      final plain = aes256EcbBlock(enc.fileKey, enc.perms, encrypt: false);
      final p = plain[0] | (plain[1] << 8) | (plain[2] << 16) | (plain[3] << 24);
      expect(p.toSigned(32), -4);
      expect(plain.sublist(4, 8), [0xFF, 0xFF, 0xFF, 0xFF]);
      expect(String.fromCharCodes(plain.sublist(8, 12)), 'Tadb');
    });

    test('/Encrypt sözlüğü V5/R6/AESV3', () {
      final d = enc.encryptDict();
      expect(d['V'], 5);
      expect(d['R'], 6);
      expect(d['P'], -4);
      expect(d['Length'], 256);
      expect(d['EncryptMetadata'], true);
      expect(d.nameOf('StmF'), 'StdCF');
      expect(d.nameOf('StrF'), 'StdCF');
      final cf = (d['CF']! as PdfDict)['StdCF']! as PdfDict;
      expect(cf.nameOf('CFM'), 'AESV3');
      expect(cf.nameOf('AuthEvent'), 'DocOpen');
      expect(cf['Length'], 32);
      expect((d['U']! as PdfString).bytes, enc.u);
      expect((d['Perms']! as PdfString).bytes, enc.perms);
    });
  });

  group('AES-256-CBC dize/akış şifreleme', () {
    final enc = PdfEncryptor.create('a', random: Random(1));

    test('uzunluk = IV + PKCS#7 dolgulu; çözülünce aynı', () {
      for (final n in [0, 1, 15, 16, 17, 31, 32, 1000]) {
        final plain = Uint8List.fromList(List.generate(n, (i) => (i * 7) & 0xFF));
        final c = enc.encrypt(plain);
        expect(c.length, PdfEncryptor.encryptedLength(n));
        expect(aes256CbcDecryptWithIv(enc.fileKey, c), plain);
      }
    });

    test('parçalı akış şifreleme tek seferlikle aynı düzeni verir', () {
      final plain = Uint8List.fromList(List.generate(5000, (i) => (i * 13 + 5) & 0xFF));
      final s = enc.startStream();
      final out = BytesBuilder();
      var at = 0;
      for (final size in [1, 7, 16, 100, 3, 2048, 5000]) {
        final end = min(plain.length, at + size);
        out.add(s.add(Uint8List.sublistView(plain, at, end)));
        at = end;
        if (at >= plain.length) break;
      }
      out.add(s.add(Uint8List.sublistView(plain, at)));
      out.add(s.finish());
      final c = out.takeBytes();
      expect(c.length, PdfEncryptor.encryptedLength(plain.length));
      expect(aes256CbcDecryptWithIv(enc.fileKey, c), plain);
    });

    test('her şifrelemede rastgele IV', () {
      final plain = Uint8List.fromList([1, 2, 3]);
      expect(enc.encrypt(plain), isNot(enc.encrypt(plain)));
    });
  });
}
