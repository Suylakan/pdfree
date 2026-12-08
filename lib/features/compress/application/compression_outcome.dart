import 'package:flutter/foundation.dart';

/// Sıkıştırmanın "değdi" sayılması için çıktının en fazla bu oranda olması gerekir
/// (en az %3 küçülme). Daha azı için kullanıcıya yeni dosya önerilmez.
const double kMinCompressionRatio = 0.97;

/// Sıkıştırma öncesi / sonrası dosya boyutlarının karşılaştırması.
@immutable
class CompressionOutcome {
  const CompressionOutcome({required this.before, required this.after});

  /// Kullanıcının dosyasının boyutu (bayt).
  final int before;

  /// Sıkıştırılmış dosyanın boyutu (bayt).
  final int after;

  /// Yüzde kaç küçüldü (0–100). Aşağı yuvarlanır: küçülme abartılmasın.
  int get savedPercent {
    if (before <= 0 || after >= before) return 0;
    return ((before - after) * 100 ~/ before).clamp(0, 100);
  }

  /// Yeni dosyayı kaydetmeye değer mi? (En az %3 küçüldüyse.)
  bool get isWorthwhile => before > 0 && after >= 0 && after < before * kMinCompressionRatio;

  @override
  bool operator ==(Object other) => other is CompressionOutcome && other.before == before && other.after == after;

  @override
  int get hashCode => Object.hash(before, after);

  @override
  String toString() => 'CompressionOutcome($before → $after)';
}
