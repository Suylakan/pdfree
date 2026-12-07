import 'package:flutter/foundation.dart';

/// Açılmış bir kaynak PDF dosyasının özeti (saf veri, motordan bağımsız).
///
/// Asıl PDF tutamacı (handle) PDF motorunun içinde, [id] ile eşlenerek saklanır;
/// böylece iş mantığı ve testler pdfrx'e bağımlı olmaz.
@immutable
class SourceDocument {
  const SourceDocument({
    required this.id,
    required this.path,
    required this.fileName,
    required this.pageCount,
    required this.isEncrypted,
    required this.fileSize,
  });

  /// Oturum içinde benzersiz kimlik.
  final String id;

  /// Dosyanın tam yolu.
  final String path;

  final String fileName;
  final int pageCount;
  final bool isEncrypted;

  /// Bayt cinsinden boyut.
  final int fileSize;

  @override
  bool operator ==(Object other) =>
      other is SourceDocument &&
      other.id == id &&
      other.path == path &&
      other.fileName == fileName &&
      other.pageCount == pageCount &&
      other.isEncrypted == isEncrypted &&
      other.fileSize == fileSize;

  @override
  int get hashCode => Object.hash(id, path, fileName, pageCount, isEncrypted, fileSize);

  @override
  String toString() => 'SourceDocument($id, $fileName, $pageCount pages)';
}
