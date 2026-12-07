import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../domain/saved_signature.dart';

/// Kayıtlı imzaları uygulamanın özel klasöründe bir JSON dosyasında tutar.
///
/// Yalnızca cihazda kalır; Android'de otomatik bulut yedeği kapalıdır.
class SignatureRepository {
  SignatureRepository(this._directory);

  static const fileName = 'signatures.v1.json';
  static const maxSignatures = 10;

  final Future<Directory> Function() _directory;

  Future<File> get _file async => File(p.join((await _directory()).path, fileName));

  Future<List<SavedSignature>> load() async {
    final file = await _file;
    if (!await file.exists()) return const [];
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return const [];
      return decoded.map(SavedSignature.tryFromJson).whereType<SavedSignature>().toList(growable: false);
    } on FormatException {
      return const [];
    }
  }

  Future<void> save(List<SavedSignature> signatures) async {
    final file = await _file;
    await file.parent.create(recursive: true);
    // Önce geçici dosyaya yaz, sonra taşı: yarım yazılmış dosya oluşmaz.
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode([for (final s in signatures) s.toJson()]), flush: true);
    await temp.rename(file.path);
  }
}

final signatureRepositoryProvider = Provider<SignatureRepository>(
  (ref) => SignatureRepository(getApplicationSupportDirectory),
);
