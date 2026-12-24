/// Default-enabled flags for `ext.leonard.core.screenshot`,
/// keyed by model capability. Read by the harness per turn.
class ScreenshotConfig {
  /// Default ON for vision-capable models (PRD §11.1, §16.3).
  static const bool defaultEnabledForVisionModel = true;

  /// Default OFF for text-only models (PRD §11.1).
  static const bool defaultEnabledForTextModel = false;

  /// Total budget for in-process capture and PNG encoding.
  static const Duration captureTimeout = Duration(seconds: 3);

  /// The earlier name of [captureTimeout].
  @Deprecated('Use captureTimeout instead.')
  static const Duration inspectorCaptureTimeout = captureTimeout;

  const ScreenshotConfig._();
}
