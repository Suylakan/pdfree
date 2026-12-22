import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/pdf/font_coverage.dart';
import 'export_plan_builder.dart';

/// Kaydederken gömülen fontun çizebildiği karakterler.
final embeddedFontCoverageProvider = FutureProvider<FontCoverage>((ref) async {
  final bytes = (await rootBundle.load(kTextBoxFontAsset)).buffer.asUint8List();
  return FontCoverage.parse(bytes);
});
