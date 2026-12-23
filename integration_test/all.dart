import 'app_flow_test.dart' as app_flow;
import 'ocr_flow_test.dart' as ocr_flow;
import 'ocr_test.dart' as ocr;
import 'text_edit_flow_test.dart' as text_edit_flow;

/// Bütün pencere testleri TEK uygulamada (dosya başına ayrı derleme olmadan):
/// `flutter test integration_test/all.dart -d windows`
void main() {
  ocr.main();
  ocr_flow.main();
  text_edit_flow.main();
  app_flow.main();
}
