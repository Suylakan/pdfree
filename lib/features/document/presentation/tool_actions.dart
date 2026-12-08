import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../compress/presentation/compress_flow.dart';
import '../../convert/presentation/export_images_flow.dart';

/// Düzenleyici menüsündeki araçların giriş noktaları (akışlar kendi özelliklerinde).
Future<void> compressDocumentAction(WidgetRef ref, BuildContext context) => compressDocument(ref, context);

Future<void> exportImagesAction(WidgetRef ref, BuildContext context, {required int currentPage}) =>
    exportPagesAsImages(ref, context, currentPage: currentPage);
