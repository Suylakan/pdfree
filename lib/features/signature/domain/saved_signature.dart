import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// Kaydedilmiş, tekrar kullanılabilir imza (vektör).
///
/// Noktalar imzanın sınır kutusuna göre 0..1 aralığında normalize edilir; böylece
/// imza hangi boyutta yerleştirilirse yerleştirilsin keskin kalır.
@immutable
class SavedSignature {
  const SavedSignature({
    required this.id,
    required this.strokes,
    required this.aspectRatio,
    required this.color,
    required this.strokeWidthRatio,
    required this.createdAt,
  });

  final String id;
  final List<List<Offset>> strokes;

  /// Genişlik / yükseklik.
  final double aspectRatio;
  final int color;

  /// Çizgi kalınlığı / imza yüksekliği.
  final double strokeWidthRatio;
  final DateTime createdAt;

  /// Çizim alanındaki ham çizgilerden imza oluşturur. Boşsa `null`.
  static SavedSignature? fromStrokes({
    required String id,
    required List<List<Offset>> strokes,
    required double penWidth,
    required int color,
    DateTime? createdAt,
  }) {
    final points = strokes.expand((s) => s).toList();
    if (points.isEmpty) return null;
    var minX = points.first.dx, maxX = minX, minY = points.first.dy, maxY = minY;
    for (final p in points) {
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    // Kalem kalınlığı kadar pay bırak ki kenarlar kırpılmasın.
    final pad = penWidth / 2;
    minX -= pad;
    minY -= pad;
    maxX += pad;
    maxY += pad;
    final w = math.max(maxX - minX, 1.0);
    final h = math.max(maxY - minY, 1.0);
    return SavedSignature(
      id: id,
      strokes: [
        for (final s in strokes)
          if (s.isNotEmpty) [for (final p in s) Offset((p.dx - minX) / w, (p.dy - minY) / h)],
      ],
      aspectRatio: w / h,
      color: color,
      strokeWidthRatio: penWidth / h,
      createdAt: createdAt ?? DateTime.now(),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'aspectRatio': aspectRatio,
    'color': color,
    'strokeWidthRatio': strokeWidthRatio,
    'createdAt': createdAt.toUtc().toIso8601String(),
    // Yer kazanmak için noktalar düz liste: [x0, y0, x1, y1, ...] (4 ondalık yeterli)
    'strokes': [
      for (final s in strokes) [for (final p in s) ...[_round(p.dx), _round(p.dy)]],
    ],
  };

  static double _round(double v) => (v * 10000).roundToDouble() / 10000;

  static SavedSignature? tryFromJson(Object? json) {
    if (json is! Map) return null;
    try {
      final strokes = <List<Offset>>[];
      for (final s in json['strokes'] as List) {
        final flat = (s as List).cast<num>();
        strokes.add([for (var i = 0; i + 1 < flat.length; i += 2) Offset(flat[i].toDouble(), flat[i + 1].toDouble())]);
      }
      return SavedSignature(
        id: json['id'] as String,
        strokes: strokes,
        aspectRatio: (json['aspectRatio'] as num).toDouble(),
        color: json['color'] as int,
        strokeWidthRatio: (json['strokeWidthRatio'] as num).toDouble(),
        createdAt: DateTime.parse(json['createdAt'] as String).toLocal(),
      );
    } catch (_) {
      return null;
    }
  }
}
