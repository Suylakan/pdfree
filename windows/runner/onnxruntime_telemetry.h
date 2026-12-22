#ifndef RUNNER_ONNXRUNTIME_TELEMETRY_H_
#define RUNNER_ONNXRUNTIME_TELEMETRY_H_

// Disables the ETW telemetry events that Microsoft's official ONNX Runtime build for
// Windows emits by default. PDFree collects no usage data, so this must run before the
// first ONNX Runtime session is created.
//
// Returns false if the runtime rejected the request.
bool DisableOnnxRuntimeTelemetry();

#endif  // RUNNER_ONNXRUNTIME_TELEMETRY_H_
