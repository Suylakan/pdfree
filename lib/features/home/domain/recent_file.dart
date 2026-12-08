import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// "Son açılanlar" listesindeki bir kayıt. Yalnızca cihazda saklanır.
@immutable
class RecentFile {
  const RecentFile({
    required this.path,
    required this.name,
    required this.openedAt,
    this.pageCount,
    this.fileSize,
  });

  final String path;
  final String name;
  final DateTime openedAt;
  final int? pageCount;

  /// Bayt cinsinden boyut. Yalnızca mobilde seçici kopyaları için tutulur:
  /// aynı belgenin farklı önbellek kopyaları ad + boyutla eşlenir.
  final int? fileSize;

  String get directory => p.dirname(path);

  Map<String, Object?> toJson() => {
    'path': path,
    'name': name,
    'openedAt': openedAt.toUtc().toIso8601String(),
    'pageCount': pageCount,
    if (fileSize != null) 'size': fileSize,
  };

  /// Bozuk kayıtta `null` döner (liste okunurken atlanır).
  static RecentFile? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final path = json['path'];
    final name = json['name'];
    final openedAt = DateTime.tryParse(json['openedAt']?.toString() ?? '');
    final pageCount = json['pageCount'];
    final size = json['size'];
    if (path is! String || path.isEmpty || name is! String || openedAt == null) return null;
    return RecentFile(
      path: path,
      name: name,
      openedAt: openedAt.toLocal(),
      pageCount: pageCount is int ? pageCount : null,
      fileSize: size is int ? size : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RecentFile &&
      other.path == path &&
      other.name == name &&
      other.openedAt == openedAt &&
      other.pageCount == pageCount &&
      other.fileSize == fileSize;

  @override
  int get hashCode => Object.hash(path, name, openedAt, pageCount, fileSize);
}
