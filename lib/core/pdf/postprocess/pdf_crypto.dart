import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/api.dart' show KeyParameter, ParametersWithIV;
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/cbc.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/digests/sha384.dart';
import 'package:pointycastle/digests/sha512.dart';

import 'pdf_objects.dart';

/// PDF Standart güvenlik işleyicisi, /V 5 /R 6 (AES-256, ISO 32000-2).
///
/// Sahip şifresi = kullanıcı şifresi, tüm izinler (/P -4), meta veriler de şifrelenir.
class PdfEncryptor {
  PdfEncryptor._(this.fileKey, this.u, this.ue, this.o, this.oe, this.perms, this._random);

  /// Rastgele 32 baytlık dosya anahtarıyla yeni şifreleyici.
  factory PdfEncryptor.create(String password, {Random? random}) {
    final rnd = random ?? Random.secure();
    final key = randomBytes(rnd, 32);
    final pw = passwordBytes(password);

    // Algoritma 8: /U ve /UE
    final uSalts = randomBytes(rnd, 16); // 8 doğrulama + 8 anahtar tuzu
    final u = Uint8List(48)
      ..setAll(0, hashR6(pw, Uint8List.sublistView(uSalts, 0, 8), Uint8List(0)))
      ..setAll(32, uSalts);
    final ue = aes256CbcNoPad(hashR6(pw, Uint8List.sublistView(uSalts, 8, 16), Uint8List(0)), key);

    // Algoritma 9: /O ve /OE (udata = /U)
    final oSalts = randomBytes(rnd, 16);
    final o = Uint8List(48)
      ..setAll(0, hashR6(pw, Uint8List.sublistView(oSalts, 0, 8), u))
      ..setAll(32, oSalts);
    final oe = aes256CbcNoPad(hashR6(pw, Uint8List.sublistView(oSalts, 8, 16), u), key);

    // Algoritma 10: /Perms
    final permsPlain = Uint8List(16);
    final p = permissions & 0xFFFFFFFF;
    for (var i = 0; i < 4; i++) {
      permsPlain[i] = (p >> (8 * i)) & 0xFF;
    }
    permsPlain.fillRange(4, 8, 0xFF);
    permsPlain[8] = 0x54; // 'T': meta veriler şifreli
    permsPlain[9] = 0x61; // 'a'
    permsPlain[10] = 0x64; // 'd'
    permsPlain[11] = 0x62; // 'b'
    permsPlain.setAll(12, randomBytes(rnd, 4));
    final perms = aes256EcbBlock(key, permsPlain);

    return PdfEncryptor._(key, u, ue, o, oe, perms, rnd);
  }

  /// Tüm izinler.
  static const int permissions = -4;

  final Uint8List fileKey;
  final Uint8List u;
  final Uint8List ue;
  final Uint8List o;
  final Uint8List oe;
  final Uint8List perms;
  final Random _random;

  /// `/Encrypt` sözlüğü (kendisi şifrelenmez).
  PdfDict encryptDict() => PdfDict({
        'Filter': const PdfName('Standard'),
        'V': 5,
        'R': 6,
        'Length': 256,
        'P': permissions,
        'EncryptMetadata': true,
        'CF': PdfDict({
          'StdCF': PdfDict({
            'AuthEvent': const PdfName('DocOpen'),
            'CFM': const PdfName('AESV3'),
            'Length': 32,
          }),
        }),
        'StmF': const PdfName('StdCF'),
        'StrF': const PdfName('StdCF'),
        'U': PdfString(u, hex: true),
        'UE': PdfString(ue, hex: true),
        'O': PdfString(o, hex: true),
        'OE': PdfString(oe, hex: true),
        'Perms': PdfString(perms, hex: true),
      });

  /// Dize / küçük akış: rastgele IV + AES-256-CBC + PKCS#7.
  Uint8List encrypt(Uint8List plain) {
    final enc = startStream();
    final body = enc.add(plain);
    final tail = enc.finish();
    return Uint8List(body.length + tail.length)
      ..setAll(0, body)
      ..setAll(body.length, tail);
  }

  /// Parça parça şifreleme (büyük akışlar belleğe alınmaz).
  AesCbcStreamEncryptor startStream() => AesCbcStreamEncryptor(fileKey, randomBytes(_random, 16));

  /// Şifreli uzunluk: IV (16) + dolgulu veri.
  static int encryptedLength(int plainLength) => 16 + (plainLength ~/ 16 + 1) * 16;
}

/// AES-256-CBC akış şifreleyici; ilk çıktı IV'dir, sonda PKCS#7 dolgusu.
class AesCbcStreamEncryptor {
  AesCbcStreamEncryptor(Uint8List key, this._iv) {
    _cipher.init(true, ParametersWithIV(KeyParameter(key), _iv));
  }

  final Uint8List _iv;
  final CBCBlockCipher _cipher = CBCBlockCipher(AESEngine());
  final Uint8List _pending = Uint8List(16);
  int _pendingLength = 0;
  bool _ivSent = false;

  /// [data]'yı ekler; hazır şifreli baytları döndürür.
  Uint8List add(Uint8List data) {
    final total = _pendingLength + data.length;
    final blocks = total ~/ 16;
    final prefix = _ivSent ? 0 : 16;
    final out = Uint8List(prefix + blocks * 16);
    if (!_ivSent) {
      out.setAll(0, _iv);
      _ivSent = true;
    }
    var inPos = 0;
    var outPos = prefix;
    if (blocks > 0 && _pendingLength > 0) {
      final take = 16 - _pendingLength;
      _pending.setRange(_pendingLength, 16, data);
      _cipher.processBlock(_pending, 0, out, outPos);
      outPos += 16;
      inPos = take;
      _pendingLength = 0;
    }
    while (data.length - inPos >= 16) {
      _cipher.processBlock(data, inPos, out, outPos);
      inPos += 16;
      outPos += 16;
    }
    final rest = data.length - inPos;
    if (rest > 0) {
      _pending.setRange(_pendingLength, _pendingLength + rest, data, inPos);
      _pendingLength += rest;
    }
    return out;
  }

  /// Son blok (PKCS#7 dolgusu ile).
  Uint8List finish() {
    final prefix = _ivSent ? 0 : 16;
    final out = Uint8List(prefix + 16);
    if (!_ivSent) {
      out.setAll(0, _iv);
      _ivSent = true;
    }
    final pad = 16 - _pendingLength;
    _pending.fillRange(_pendingLength, 16, pad);
    _cipher.processBlock(_pending, 0, out, prefix);
    _pendingLength = 0;
    return out;
  }
}

/// Şifre baytları: UTF-8, en çok 127 bayt.
Uint8List passwordBytes(String password) {
  final bytes = utf8.encode(password);
  return Uint8List.fromList(bytes.length > 127 ? bytes.sublist(0, 127) : bytes);
}

Uint8List randomBytes(Random random, int length) {
  final out = Uint8List(length);
  for (var i = 0; i < length; i++) {
    out[i] = random.nextInt(256);
  }
  return out;
}

/// ISO 32000-2 Algoritma 2.B (R6 parola özeti); 32 bayt döndürür.
Uint8List hashR6(Uint8List password, Uint8List salt, Uint8List userData) {
  var k = SHA256Digest().process(_concat([password, salt, userData]));
  var e = Uint8List(0);
  var round = 0;
  while (round < 64 || e[e.length - 1] > round - 32) {
    final block = _concat([password, k, userData]);
    final k1 = Uint8List(block.length * 64);
    for (var i = 0; i < 64; i++) {
      k1.setAll(i * block.length, block);
    }
    final cipher = CBCBlockCipher(AESEngine())
      ..init(true, ParametersWithIV(KeyParameter(Uint8List.sublistView(k, 0, 16)), Uint8List.sublistView(k, 16, 32)));
    e = Uint8List(k1.length);
    for (var off = 0; off < k1.length; off += 16) {
      cipher.processBlock(k1, off, e, off);
    }
    // İlk 16 baytın 128 bit büyük sayı olarak mod 3'ü = bayt toplamının mod 3'ü (256 ≡ 1 mod 3).
    var sum = 0;
    for (var i = 0; i < 16; i++) {
      sum += e[i];
    }
    k = switch (sum % 3) {
      0 => SHA256Digest().process(e),
      1 => SHA384Digest().process(e),
      _ => SHA512Digest().process(e),
    };
    round++;
  }
  return Uint8List.fromList(Uint8List.sublistView(k, 0, 32));
}

/// AES-256-CBC, IV = 0, dolgusuz (/UE, /OE için; veri 16'nın katı olmalı).
Uint8List aes256CbcNoPad(Uint8List key, Uint8List data, {bool encrypt = true}) {
  final cipher = CBCBlockCipher(AESEngine())..init(encrypt, ParametersWithIV(KeyParameter(key), Uint8List(16)));
  final out = Uint8List(data.length);
  for (var off = 0; off < data.length; off += 16) {
    cipher.processBlock(data, off, out, off);
  }
  return out;
}

/// AES-256-ECB tek blok (/Perms).
Uint8List aes256EcbBlock(Uint8List key, Uint8List block, {bool encrypt = true}) {
  final engine = AESEngine()..init(encrypt, KeyParameter(key));
  final out = Uint8List(16);
  engine.processBlock(block, 0, out, 0);
  return out;
}

/// AES-256-CBC çözme (IV önde, PKCS#7) — testler için.
Uint8List aes256CbcDecryptWithIv(Uint8List key, Uint8List data) {
  if (data.length < 32 || data.length % 16 != 0) throw const PdfFormatException('Şifreli veri uzunluğu geçersiz');
  final cipher = CBCBlockCipher(AESEngine())
    ..init(false, ParametersWithIV(KeyParameter(key), Uint8List.sublistView(data, 0, 16)));
  final out = Uint8List(data.length - 16);
  for (var off = 16; off < data.length; off += 16) {
    cipher.processBlock(data, off, out, off - 16);
  }
  final pad = out.last;
  if (pad < 1 || pad > 16) throw const PdfFormatException('Dolgu geçersiz');
  return Uint8List.sublistView(out, 0, out.length - pad);
}

Uint8List _concat(List<Uint8List> parts) {
  final out = Uint8List(parts.fold(0, (n, p) => n + p.length));
  var at = 0;
  for (final p in parts) {
    out.setAll(at, p);
    at += p.length;
  }
  return out;
}
