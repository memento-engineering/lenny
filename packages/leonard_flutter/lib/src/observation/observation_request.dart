import 'dart:developer' as developer;

/// Stability policy selector for [getStableObservation] (PRD §9.1).
///
/// - [actionRelative] (default): terminate on all-idle (framework +
///   extensions) or `actionRelativeBudgetMs` elapsed, unless a route or
///   semantics change comes first. A change starts a settle that ends after
///   `quietFrameN` consecutive idle frames (lenny-r1k2x), reported under the
///   change that started it. A route change's settle is capped by
///   `actionRelativeSettleBudgetMs`; a semantics-only change's by
///   `actionRelativeBudgetMs`.
/// - [quietFrame]: terminate after `quietFrameN` consecutive idle
///   frames. No wall-clock cap on this policy itself.
/// - [boundedStability]: terminate on quiet-frame condition OR
///   `boundedStabilityBudgetMs` elapsed. On budget the response is still
///   captured and tagged.
/// - [none]: poll the framework and the extensions once and terminate, busy or
///   not. The loop waits for no frame. The waits inside the semantics capture
///   and the screenshot capture stay, as under every policy.
enum StabilityPolicy { actionRelative, quietFrame, boundedStability, none }

/// Wire mapping for [StabilityPolicy].
///
/// Wire tokens are kebab-case to match the JSON contract documented in
/// PRD §9.1; in-Dart enum names are camelCase.
const Map<StabilityPolicy, String> kStabilityPolicyWireNames =
    <StabilityPolicy, String>{
      StabilityPolicy.actionRelative: 'action-relative',
      StabilityPolicy.quietFrame: 'quiet-frame',
      StabilityPolicy.boundedStability: 'bounded-stability',
      StabilityPolicy.none: 'none',
    };

/// Hard upper bound for any `*BudgetMs` request override (PRD §9.1).
///
/// Requests above this value are clamped down and a single
/// `developer.log` warning is emitted per offending field.
const int kMaxBudgetMs = 30000;

/// Default `actionRelativeBudgetMs` per PRD §9.1.
const int kDefaultActionRelativeBudgetMs = 800;

/// Default `quietFrameN` per PRD §9.1.
const int kDefaultQuietFrameN = 2;

/// Default `boundedStabilityBudgetMs` per PRD §9.1.
const int kDefaultBoundedStabilityBudgetMs = 1500;

/// Default `actionRelativeSettleBudgetMs`: the wall-clock cap, from the start
/// of the observation, for an action-relative settle after a route change.
/// Long enough for a page transition (about 300 to 500 ms) to finish after
/// the action's own latency. A semantics-only change settles within
/// `actionRelativeBudgetMs` instead.
const int kDefaultActionRelativeSettleBudgetMs = 1500;

/// Decoded request payload for `ext.leonard.core.get_stable_observation`.
class ObservationRequest {
  const ObservationRequest({
    this.policy = StabilityPolicy.actionRelative,
    this.actionRelativeBudgetMs = kDefaultActionRelativeBudgetMs,
    this.actionRelativeSettleBudgetMs = kDefaultActionRelativeSettleBudgetMs,
    this.quietFrameN = kDefaultQuietFrameN,
    this.boundedStabilityBudgetMs = kDefaultBoundedStabilityBudgetMs,
    this.includeScreenshot = false,
    this.since,
  });

  /// Selected policy. Defaults to [StabilityPolicy.actionRelative].
  final StabilityPolicy policy;

  /// Wall-clock cap for `action-relative` policy, in ms.
  final int actionRelativeBudgetMs;

  /// Wall-clock cap for an `action-relative` settle after a route change, in
  /// ms from the start of the observation. A value below
  /// [actionRelativeBudgetMs] is raised to it.
  final int actionRelativeSettleBudgetMs;

  /// Required idle-frame streak length for `quiet-frame` policy.
  final int quietFrameN;

  /// Wall-clock cap for `bounded-stability` policy, in ms.
  final int boundedStabilityBudgetMs;

  /// When `true`, the response includes `screenshot_png_b64`.
  final bool includeScreenshot;

  /// The revision the reader holds, or null when it names none. The response
  /// has the changes since then when the app still holds that revision, and the
  /// whole document otherwise.
  final String? since;

  /// Decode the JSON shape supplied via the VM service extension.
  ///
  /// `policy` is parsed by wire token (`action-relative`, `quiet-frame`,
  /// `bounded-stability`, `none`). Unknown tokens throw [FormatException].
  ///
  /// `since` is taken as it was sent. A value that is no string reads as none.
  ///
  /// Any `*BudgetMs` strictly greater than [kMaxBudgetMs] is clamped to
  /// [kMaxBudgetMs] and a `developer.log` warning is emitted naming the
  /// field. Negative budgets are clamped to `0` without warning (defence
  /// in depth — the policy loop also bounds these).
  factory ObservationRequest.fromJson(Map<String, dynamic> j) {
    final StabilityPolicy policy = _policyFromWire(j['policy']);

    final int ar = _clampBudget(
      j['actionRelativeBudgetMs'],
      kDefaultActionRelativeBudgetMs,
      'actionRelativeBudgetMs',
    );
    final int ars = _clampBudget(
      j['actionRelativeSettleBudgetMs'],
      kDefaultActionRelativeSettleBudgetMs,
      'actionRelativeSettleBudgetMs',
    );
    final int qn = _clampQuietFrameN(j['quietFrameN']);
    final int bs = _clampBudget(
      j['boundedStabilityBudgetMs'],
      kDefaultBoundedStabilityBudgetMs,
      'boundedStabilityBudgetMs',
    );

    final dynamic rawScreenshot = j['includeScreenshot'];
    final bool includeScreenshot = rawScreenshot is bool
        ? rawScreenshot
        : false;
    final dynamic rawSince = j['since'];

    return ObservationRequest(
      policy: policy,
      actionRelativeBudgetMs: ar,
      actionRelativeSettleBudgetMs: ars,
      quietFrameN: qn,
      boundedStabilityBudgetMs: bs,
      includeScreenshot: includeScreenshot,
      since: rawSince is String ? rawSince : null,
    );
  }

  /// Decode the VM-extension parameter map into an [ObservationRequest].
  ///
  /// `developer.registerExtension` hands us a flat `Map<String, String>`.
  /// Every field is a scalar, parsed from its string form. An unknown
  /// parameter is passed over, whatever its value.
  factory ObservationRequest.fromVmParams(Map<String, String> params) {
    final Map<String, dynamic> j = <String, dynamic>{};
    for (final MapEntry<String, String> e in params.entries) {
      switch (e.key) {
        case 'includeScreenshot':
          j[e.key] = e.value == 'true';
          break;
        case 'actionRelativeBudgetMs':
        case 'actionRelativeSettleBudgetMs':
        case 'quietFrameN':
        case 'boundedStabilityBudgetMs':
          j[e.key] = int.tryParse(e.value) ?? e.value;
          break;
        default:
          j[e.key] = e.value;
      }
    }
    return ObservationRequest.fromJson(j);
  }

  static StabilityPolicy _policyFromWire(dynamic raw) {
    if (raw == null) return StabilityPolicy.actionRelative;
    final String token = raw.toString();
    for (final MapEntry<StabilityPolicy, String> e
        in kStabilityPolicyWireNames.entries) {
      if (e.value == token) return e.key;
    }
    throw FormatException(
      'Unknown stability policy: "$token". '
      'Expected one of ${kStabilityPolicyWireNames.values.toList()}.',
    );
  }

  static int _clampBudget(dynamic raw, int fallback, String fieldName) {
    final int value = _toInt(raw, fallback);
    if (value > kMaxBudgetMs) {
      developer.log(
        '$fieldName=$value exceeds kMaxBudgetMs=$kMaxBudgetMs; clamped.',
        name: 'exploration',
      );
      return kMaxBudgetMs;
    }
    if (value < 0) return 0;
    return value;
  }

  static int _clampQuietFrameN(dynamic raw) {
    final int value = _toInt(raw, kDefaultQuietFrameN);
    if (value < 1) return 1;
    return value;
  }

  static int _toInt(dynamic raw, int fallback) {
    if (raw == null) return fallback;
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) {
      final int? parsed = int.tryParse(raw);
      if (parsed != null) return parsed;
    }
    return fallback;
  }
}
