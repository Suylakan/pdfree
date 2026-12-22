#include "onnxruntime_telemetry.h"

#include <onnxruntime_c_api.h>

bool DisableOnnxRuntimeTelemetry() {
  const OrtApi* api = OrtGetApiBase()->GetApi(ORT_API_VERSION);
  if (api == nullptr) {
    return false;
  }
  // The environment is a process-wide singleton: the OCR plugin gets this same instance.
  // It is intentionally never released, so the setting lasts for the life of the app.
  static OrtEnv* env = nullptr;
  OrtStatus* status = api->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "PDFree", &env);
  if (status == nullptr) {
    status = api->DisableTelemetryEvents(env);
  }
  if (status != nullptr) {
    api->ReleaseStatus(status);
    return false;
  }
  return true;
}
