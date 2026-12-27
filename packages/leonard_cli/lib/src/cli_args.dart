/// Argument parser for `leonard_cli`. Pure value types — no
/// `dart:io`. The thin wrapper [parseCliArgs] turns argv into a typed
/// [CliArgs] or throws [CliUsageError]; [buildParser] is exposed so the
/// `--help` path can render usage text.
library;

import 'package:args/args.dart';
import 'package:leonard_acp/leonard_acp.dart' show AcpAgentSpec, acpAgentSpecs;
import 'package:leonard_agent/leonard_agent.dart'
    show StabilityPolicy, SwiftInferReasoningEffort;

/// Model tier selected via `--model`. Each tier has a fixed default
/// configuration applied by `provider_factory.dart` (PRD §16.4).
enum ModelTier { qwenMlx, claude, openai }

/// ACP agent processes selectable independently from [ModelTier].
///
/// Agent-specific launch details live in [AcpAgentSpec] factory values so
/// adding another harness remains a catalog entry rather than a provider or
/// driver branch.
final Map<String, AcpAgentSpec> acpHarnesses = acpAgentSpecs;

/// How `--launch` boots the target. Pure mirror of `launcher.dart`'s
/// `TargetRunner` (kept here so `cli_args` stays `dart:io`-free); mapped to
/// it at the io boundary in `run.dart`.
enum LaunchRunner { flutter, dart }

/// Parsed CLI arguments. The `goal` may still be `null` here when
/// `--goal` was omitted; the caller (`runCli`) reads [goalFile] or stdin.
class CliArgs {
  const CliArgs({
    required this.goal,
    required this.vmUri,
    required this.tier,
    required this.outputPath,
    required this.policy,
    required this.extensions,
    this.goalFile,
    this.modelId,
    this.harness,
    this.reasoningEffort,
    this.maxTokens,
    this.actionEnvironmentNames = const <String>[],
    this.launch = false,
    this.runner = LaunchRunner.flutter,
    this.device,
    this.target,
    this.agentsMdPath,
    this.turnBudget,
    this.wallClockBudget,
    this.coreBudgetBytes,
    this.probeArtifactPath,
    this.doneReasonPattern,
    this.doneEvidencePattern,
    this.goldensDir,
    this.framesDir,
    this.updateGoldens = false,
    this.goldenChannelTolerance = 8,
    this.goldenMaxDiffRatio = 0.0,
    this.summaryJsonPath,
    this.priceInputPerMTok,
    this.priceOutputPerMTok,
  });

  /// Goal to drive the app toward, supplied via `--goal`. `null` means use
  /// [goalFile], or read from stdin when that is also absent.
  final String? goal;

  /// UTF-8 goal file loaded by `runCli`; mutually exclusive with [goal].
  final String? goalFile;

  /// Flutter VM service ws:// URI. `null` when `--launch` is set (the URI is
  /// discovered at runtime by booting the target); non-null otherwise.
  /// Exactly one of [vmUri] / [launch] is provided.
  final Uri? vmUri;

  /// When true, boot the target ([runner] / [device] / [target]) and drive
  /// the discovered URI. Mutually exclusive with [vmUri].
  final bool launch;

  /// `--launch`: how to boot the target.
  final LaunchRunner runner;

  /// `--launch`: Flutter device id (`-d`); only meaningful with
  /// [LaunchRunner.flutter]. `null` lets the runner pick.
  final String? device;

  /// `--launch`: entrypoint Dart file (`-t`) to run. Required when [launch].
  final String? target;

  /// Selected model tier (`--model`).
  final ModelTier tier;

  /// ACP agent process selected by `--harness`, or null to use [tier].
  final AcpAgentSpec? harness;

  /// Exact model id for the selected provider (`--model-id`). With a
  /// [harness], this becomes its ACP model pin. Otherwise it outranks the
  /// tier's environment variable (`SWIFT_INFER_MODEL` on qwen-mlx) and the
  /// per-tier default. `null` leaves the selected provider's default in force.
  final String? modelId;

  /// Provider identity recorded in trajectory metadata.
  ///
  /// Direct providers retain the selected tier name. ACP providers identify
  /// the selected agent factory because the tier is bypassed for inference.
  String get modelIdentifier {
    final AcpAgentSpec? selectedHarness = harness;
    return selectedHarness == null ? tier.name : 'acp:${selectedHarness.label}';
  }

  /// swift-infer `reasoning_effort` for the qwen-mlx tier
  /// (`--reasoning-effort`). Outranks `SWIFT_INFER_REASONING_EFFORT` and the
  /// per-model default. `null` leaves the model-derived default in force.
  final SwiftInferReasoningEffort? reasoningEffort;

  /// swift-infer `max_tokens` for the qwen-mlx tier (`--max-tokens`). Outranks
  /// `SWIFT_INFER_MAX_TOKENS` and the driver default (16384). `null` leaves
  /// the default in force.
  final int? maxTokens;

  /// `--summary-json`: where to write the run's machine-readable summary
  /// (outcome, exit code, trajectory path and the footer's usage totals).
  /// `null` writes none.
  final String? summaryJsonPath;

  /// `--price-input-per-mtok`: dollars per million input tokens, overriding
  /// the built-in price table for whatever model runs. Set together with
  /// [priceOutputPerMTok]; `null` falls back to `LEONARD_PRICE_*` env.
  final double? priceInputPerMTok;

  /// `--price-output-per-mtok`: dollars per million output tokens.
  final double? priceOutputPerMTok;

  /// Optional `--output` override. When `null` the CLI writes to
  /// `./trajectories/<UTC-timestamp>.jsonl`.
  final String? outputPath;

  /// Caller-supplied directory containing same-named PNG baselines.
  /// `null` selects capture-only mode.
  final String? goldensDir;

  /// Optional override for captured-frame placement. `null` derives the
  /// directory from [outputPath] or the generated default trajectory path.
  final String? framesDir;

  /// Whether captured frames replace baselines instead of being compared.
  final bool updateGoldens;

  /// Maximum allowed absolute difference in an individual RGBA channel.
  final int goldenChannelTolerance;

  /// Maximum allowed ratio of pixels exceeding [goldenChannelTolerance].
  final double goldenMaxDiffRatio;

  /// Whether this invocation compares captured frames with PNG baselines.
  bool get comparesGoldens => goldensDir != null && !updateGoldens;

  /// Stability policy (`--policy`) — already mapped to the agent's
  /// [StabilityPolicy] enum.
  final StabilityPolicy policy;

  /// Extension namespaces requested via `--extensions`. Empty when not
  /// supplied.
  final List<String> extensions;

  /// Environment names whose exact `${NAME}` action arguments are resolved
  /// immediately before target dispatch.
  final List<String> actionEnvironmentNames;

  /// Optional `--agents-md` path override for the system-prompt operating
  /// guide. When `null` the CLI loads the bundled template (resolved
  /// relative to the running script); a missing bundled template falls
  /// back to an empty system prompt.
  final String? agentsMdPath;

  /// Optional `--turn-budget` override. `null` means use the LoopDriver
  /// default (120 s).
  final Duration? turnBudget;

  /// Optional `--wall-clock-minutes` session budget. `null` keeps the
  /// LeonardConfig default (15 min).
  final Duration? wallClockBudget;

  /// Positive byte budget the agent applies to the core of each observation.
  /// `null` means 32,768 bytes.
  final int? coreBudgetBytes;

  /// Path to write raw handshake and observation JSON after session start.
  final String? probeArtifactPath;

  /// Scenario-declared regular expression a `core.done` `reason` must match.
  /// `null` leaves `core.done` reasons unconstrained.
  final String? doneReasonPattern;

  /// Scenario-declared regular expression that must match some observed node
  /// label or value when `core.done` is proposed. `null` leaves `core.done`
  /// evidence unconstrained.
  final String? doneEvidencePattern;
}

/// Thrown by [parseCliArgs] for any user-facing argument error. The
/// caller renders the message + parser usage to stderr and exits 64.
class CliUsageError implements Exception {
  CliUsageError(this.message);
  final String message;

  @override
  String toString() => 'CliUsageError: $message';
}

/// Build the canonical [ArgParser]. Exposed for `--help` rendering and
/// reuse from tests.
ArgParser buildParser() => ArgParser()
  ..addOption('goal', help: 'Goal to drive the app toward (or pipe via stdin).')
  ..addOption(
    'goal-file',
    help: 'Read the goal from a UTF-8 file; mutually exclusive with --goal.',
  )
  ..addOption(
    'vm-uri',
    help: 'Flutter VM service ws:// URI (required unless --launch).',
  )
  ..addFlag(
    'launch',
    negatable: false,
    help:
        'Boot the target first (see --runner/-d/-t), discover its VM '
        'service URI, then drive it. Mutually exclusive with --vm-uri.',
  )
  ..addOption(
    'runner',
    defaultsTo: 'flutter',
    allowed: <String>['flutter', 'dart'],
    help: '--launch: how to boot the target (flutter run | dart run).',
  )
  ..addOption(
    'device',
    abbr: 'd',
    help: '--launch: Flutter device id (flutter runner only).',
  )
  ..addOption(
    'target',
    abbr: 't',
    help: '--launch: entrypoint Dart file to run.',
  )
  ..addOption(
    'model',
    defaultsTo: 'claude',
    allowed: <String>['qwen-mlx', 'claude', 'openai'],
    help: 'Model tier (PRD 16.4).',
  )
  ..addOption(
    'harness',
    allowed: acpHarnesses.keys,
    help:
        'ACP agent process for inference (separate from --model); when set, '
        'replaces the tier provider.',
  )
  ..addOption(
    'model-id',
    help:
        'Exact model id for the selected tier or ACP harness '
        '(e.g. qwen3.8-40b-a3b-8bit). Outranks SWIFT_INFER_MODEL and the '
        'selected provider default.',
  )
  ..addOption(
    'reasoning-effort',
    allowed: <String>['none', 'low', 'medium', 'high', 'xhigh'],
    help:
        'swift-infer reasoning_effort (qwen-mlx tier). Outranks '
        'SWIFT_INFER_REASONING_EFFORT; qwen3.8 ids default to medium.',
  )
  ..addOption(
    'max-tokens',
    help:
        'swift-infer max_tokens (qwen-mlx tier). Outranks '
        'SWIFT_INFER_MAX_TOKENS; defaults to 16384.',
  )
  ..addOption(
    'output',
    help: 'Trajectory path (default ./trajectories/<UTC-timestamp>.jsonl).',
  )
  ..addOption(
    'summary-json',
    help:
        'Write a run summary (outcome, exit code, tokens, latency, cost) '
        'as JSON to this path.',
  )
  ..addFlag(
    'gate-exit-codes',
    negatable: false,
    help:
        'Exit with the run verdict instead: 0 pass, 75 infra (no judgement '
        'about the app), 1 fail. The Gas City check protocol.',
  )
  ..addOption(
    'price-input-per-mtok',
    help:
        'Dollars per million input tokens for the cost estimate; overrides '
        'the built-in table (and LEONARD_PRICE_INPUT_PER_MTOK). Needs '
        '--price-output-per-mtok.',
  )
  ..addOption(
    'price-output-per-mtok',
    help:
        'Dollars per million output tokens (LEONARD_PRICE_OUTPUT_PER_MTOK). '
        'Needs --price-input-per-mtok.',
  )
  ..addOption(
    'goldens-dir',
    help: 'Directory of same-named PNG baselines; omit for capture-only.',
  )
  ..addOption(
    'frames-dir',
    help: 'Override the frame directory derived from the trajectory path.',
  )
  ..addFlag(
    'update-goldens',
    negatable: false,
    help: 'Create or overwrite PNG baselines without comparing.',
  )
  ..addOption(
    'golden-channel-tolerance',
    defaultsTo: '8',
    help: 'Maximum per-channel RGBA delta (0-255, default 8).',
  )
  ..addOption(
    'golden-max-diff-ratio',
    defaultsTo: '0.0',
    help: 'Maximum differing-pixel ratio (0.0-1.0, default 0.0).',
  )
  ..addOption(
    'policy',
    defaultsTo: 'action-relative',
    allowed: <String>['idle', 'frame-stable', 'action-relative'],
    help: 'Stability policy.',
  )
  ..addOption(
    'extensions',
    defaultsTo: '',
    help: 'Comma-separated extension namespaces (e.g. router,riverpod,dio).',
  )
  ..addMultiOption(
    'action-env',
    help:
        'Resolve exact \${NAME} action arguments from NAME at dispatch; '
        'the model and trajectory retain the placeholder.',
  )
  ..addOption(
    'agents-md',
    help:
        'Path to an AGENTS.md operating guide pinned to the system '
        'prompt. Defaults to the bundled template; missing => empty.',
  )
  ..addOption(
    'turn-budget',
    help: 'Per-turn inference timeout in seconds (default: 120).',
  )
  ..addOption(
    'wall-clock-minutes',
    help: 'Whole-session wall-clock budget in minutes (default: 15).',
  )
  ..addOption(
    'core-budget-bytes',
    help:
        'Positive byte budget the agent applies to the core of each observation (default: 32768).',
  )
  ..addOption(
    'probe-artifact',
    help: 'Write raw handshake and observation JSON after session start.',
  )
  ..addOption(
    'done-reason-pattern',
    help:
        'Regular expression a core.done reason must match; a mismatch is '
        'fed back to the model as a validation error and the turn retries.',
  )
  ..addOption(
    'done-evidence-pattern',
    help:
        'Regular expression that must match an observed node label or value '
        'when core.done is proposed; a miss is fed back to the model as a '
        'validation error and the turn retries.',
  )
  ..addFlag('help', abbr: 'h', negatable: false, help: 'Print this help.');

/// Parse argv into [CliArgs]. Throws [CliUsageError] on any malformed
/// or missing-required argument; the caller is responsible for the
/// stderr message + exit-code-64 contract.
CliArgs parseCliArgs(List<String> argv) {
  final ArgParser parser = buildParser();
  final ArgResults res;
  try {
    res = parser.parse(argv);
  } on ArgParserException catch (e) {
    throw CliUsageError(e.message);
  } on FormatException catch (e) {
    throw CliUsageError(e.message);
  }

  final String? goalFile = res['goal-file'] as String?;
  if (goalFile != null && goalFile.isNotEmpty && res['goal'] != null) {
    throw CliUsageError('--goal and --goal-file are mutually exclusive');
  }

  final List<String> actionEnvironmentNames =
      (res['action-env'] as List<String>).toSet().toList(growable: false);
  final RegExp environmentName = RegExp(r'^[A-Z][A-Z0-9_]*$');
  for (final String name in actionEnvironmentNames) {
    if (!environmentName.hasMatch(name)) {
      throw CliUsageError(
        '--action-env must be an uppercase environment name; got "$name"',
      );
    }
  }

  // Exactly one source of the VM URI: an explicit --vm-uri, or --launch
  // (which boots a target and discovers it). "No dual mode" — supplying
  // both, or neither, is a hard usage error rather than a silent pick.
  final bool launch = res['launch'] as bool;
  final Object? rawVmUri = res['vm-uri'];
  if (launch && rawVmUri != null) {
    throw CliUsageError('--launch and --vm-uri are mutually exclusive');
  }
  Uri? vmUri;
  if (!launch) {
    if (rawVmUri == null) {
      throw CliUsageError(
        'Missing required flag: --vm-uri (or use --launch to boot a target)',
      );
    }
    vmUri = Uri.tryParse(rawVmUri as String);
    if (vmUri == null || (!vmUri.isScheme('ws') && !vmUri.isScheme('wss'))) {
      throw CliUsageError('Invalid --vm-uri: must be a ws:// or wss:// URI');
    }
  }

  final LaunchRunner runner = switch (res['runner'] as String) {
    'flutter' => LaunchRunner.flutter,
    'dart' => LaunchRunner.dart,
    _ => throw CliUsageError('Invalid --runner'),
  };
  final String? device = res['device'] as String?;
  final String? target = res['target'] as String?;
  if (launch) {
    if (target == null || target.isEmpty) {
      throw CliUsageError('--launch requires --target <entrypoint.dart>');
    }
    if (runner == LaunchRunner.dart && device != null && device.isNotEmpty) {
      throw CliUsageError(
        '--device is meaningless with --runner dart; drop -d',
      );
    }
  } else {
    // Boot-only flags without --launch are a mistake, not a no-op.
    if (device != null && device.isNotEmpty) {
      throw CliUsageError('--device only applies with --launch');
    }
    if (target != null && target.isNotEmpty) {
      throw CliUsageError('--target only applies with --launch');
    }
  }

  final ModelTier tier = switch (res['model'] as String) {
    'qwen-mlx' => ModelTier.qwenMlx,
    'claude' => ModelTier.claude,
    'openai' => ModelTier.openai,
    _ => throw CliUsageError('Invalid --model'),
  };
  final AcpAgentSpec? harness = acpHarnesses[res['harness'] as String?];
  final String? rawModelId = res['model-id'] as String?;
  if (rawModelId != null && rawModelId.trim().isEmpty) {
    throw CliUsageError('--model-id must not be empty');
  }
  final String? modelId = rawModelId?.trim();

  final String? rawEffort = res['reasoning-effort'] as String?;
  final SwiftInferReasoningEffort? reasoningEffort = switch (rawEffort) {
    null => null,
    'none' => SwiftInferReasoningEffort.none,
    'low' => SwiftInferReasoningEffort.low,
    'medium' => SwiftInferReasoningEffort.medium,
    'high' => SwiftInferReasoningEffort.high,
    'xhigh' => SwiftInferReasoningEffort.xhigh,
    _ => throw CliUsageError('Invalid --reasoning-effort: "$rawEffort"'),
  };

  final String? rawMaxTokens = res['max-tokens'] as String?;
  int? maxTokens;
  if (rawMaxTokens != null) {
    maxTokens = int.tryParse(rawMaxTokens);
    if (maxTokens == null || maxTokens <= 0) {
      throw CliUsageError(
        '--max-tokens must be a positive integer; got "$rawMaxTokens"',
      );
    }
  }

  final StabilityPolicy policy = switch (res['policy'] as String) {
    'idle' => StabilityPolicy.quietFrame,
    'frame-stable' => StabilityPolicy.boundedStability,
    'action-relative' => StabilityPolicy.actionRelative,
    _ => throw CliUsageError('Invalid --policy'),
  };

  final String? goldensDir = _nonEmptyDirectory(
    res['goldens-dir'] as String?,
    'goldens-dir',
  );
  final String? framesDir = _nonEmptyDirectory(
    res['frames-dir'] as String?,
    'frames-dir',
  );
  final bool updateGoldens = res['update-goldens'] as bool;
  if (updateGoldens && goldensDir == null) {
    throw CliUsageError('--update-goldens requires --goldens-dir <dir>');
  }

  final String rawChannelTolerance = res['golden-channel-tolerance'] as String;
  final int? goldenChannelTolerance = int.tryParse(rawChannelTolerance);
  if (goldenChannelTolerance == null ||
      goldenChannelTolerance < 0 ||
      goldenChannelTolerance > 255) {
    throw CliUsageError(
      '--golden-channel-tolerance must be an integer from 0 through 255; '
      'got "$rawChannelTolerance"',
    );
  }

  final String rawMaxDiffRatio = res['golden-max-diff-ratio'] as String;
  final double? goldenMaxDiffRatio = double.tryParse(rawMaxDiffRatio);
  if (goldenMaxDiffRatio == null ||
      !goldenMaxDiffRatio.isFinite ||
      goldenMaxDiffRatio < 0.0 ||
      goldenMaxDiffRatio > 1.0) {
    throw CliUsageError(
      '--golden-max-diff-ratio must be a finite number from 0.0 through 1.0; '
      'got "$rawMaxDiffRatio"',
    );
  }

  final (double?, double?) price = parsePriceOverride(
    res['price-input-per-mtok'] as String?,
    res['price-output-per-mtok'] as String?,
    source: '--price-input-per-mtok / --price-output-per-mtok',
  );
  final String? summaryJsonPath = _nonEmptyDirectory(
    res['summary-json'] as String?,
    'summary-json',
  );

  final String extensionsRaw = (res['extensions'] as String).trim();
  final List<String> extensions = extensionsRaw.isEmpty
      ? const <String>[]
      : extensionsRaw
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList(growable: false);

  final String? rawTurnBudget = res['turn-budget'] as String?;
  Duration? turnBudget;
  if (rawTurnBudget != null) {
    final int? secs = int.tryParse(rawTurnBudget);
    if (secs == null || secs <= 0) {
      throw CliUsageError(
        '--turn-budget must be a positive integer (seconds); got "$rawTurnBudget"',
      );
    }
    turnBudget = Duration(seconds: secs);
  }

  final String? rawWallClock = res['wall-clock-minutes'] as String?;
  Duration? wallClockBudget;
  if (rawWallClock != null) {
    final int? minutes = int.tryParse(rawWallClock);
    if (minutes == null || minutes <= 0) {
      throw CliUsageError(
        '--wall-clock-minutes must be a positive integer; got "$rawWallClock"',
      );
    }
    wallClockBudget = Duration(minutes: minutes);
  }

  final String? rawCoreBudgetBytes = res['core-budget-bytes'] as String?;
  int? coreBudgetBytes;
  if (rawCoreBudgetBytes != null) {
    coreBudgetBytes = int.tryParse(rawCoreBudgetBytes);
    if (coreBudgetBytes == null || coreBudgetBytes <= 0) {
      throw CliUsageError(
        '--core-budget-bytes must be a positive integer; '
        'got "$rawCoreBudgetBytes"',
      );
    }
  }

  final String? doneReasonPattern = _validPattern(
    res['done-reason-pattern'] as String?,
    'done-reason-pattern',
  );
  final String? doneEvidencePattern = _validPattern(
    res['done-evidence-pattern'] as String?,
    'done-evidence-pattern',
  );

  return CliArgs(
    goal: res['goal'] as String?,
    goalFile: goalFile,
    modelId: modelId,
    harness: harness,
    reasoningEffort: reasoningEffort,
    maxTokens: maxTokens,
    vmUri: vmUri,
    tier: tier,
    outputPath: res['output'] as String?,
    policy: policy,
    extensions: extensions,
    actionEnvironmentNames: actionEnvironmentNames,
    launch: launch,
    runner: runner,
    device: device,
    target: target,
    agentsMdPath: res['agents-md'] as String?,
    turnBudget: turnBudget,
    wallClockBudget: wallClockBudget,
    coreBudgetBytes: coreBudgetBytes,
    probeArtifactPath: res['probe-artifact'] as String?,
    doneReasonPattern: doneReasonPattern,
    doneEvidencePattern: doneEvidencePattern,
    goldensDir: goldensDir,
    framesDir: framesDir,
    updateGoldens: updateGoldens,
    goldenChannelTolerance: goldenChannelTolerance,
    goldenMaxDiffRatio: goldenMaxDiffRatio,
    summaryJsonPath: summaryJsonPath,
    priceInputPerMTok: price.$1,
    priceOutputPerMTok: price.$2,
  );
}

/// Parses a per-million-token price pair from [rawInput] and [rawOutput].
///
/// Both absent is no override (`(null, null)`); one without the other, or a
/// value that is not a finite non-negative number, is a [CliUsageError]
/// naming [source].
(double?, double?) parsePriceOverride(
  String? rawInput,
  String? rawOutput, {
  required String source,
}) {
  if (rawInput == null && rawOutput == null) return (null, null);
  if (rawInput == null || rawOutput == null) {
    throw CliUsageError('$source must be set together');
  }
  double parse(String raw) {
    final double? value = double.tryParse(raw.trim());
    if (value == null || !value.isFinite || value < 0) {
      throw CliUsageError(
        '$source must be finite non-negative numbers; got "$raw"',
      );
    }
    return value;
  }

  return (parse(rawInput), parse(rawOutput));
}

String? _nonEmptyDirectory(String? raw, String flag) {
  if (raw == null) return null;
  final String value = raw.trim();
  if (value.isEmpty) throw CliUsageError('--$flag must not be empty');
  return value;
}

/// Returns [raw] when it compiles as a regular expression, else throws a
/// [CliUsageError] naming `--[flag]`. `null` passes through unconstrained.
String? _validPattern(String? raw, String flag) {
  if (raw == null) return null;
  if (raw.isEmpty) throw CliUsageError('--$flag must not be empty');
  try {
    RegExp(raw);
  } on FormatException catch (e) {
    throw CliUsageError(
      '--$flag is not a valid regular expression: ${e.message}',
    );
  }
  return raw;
}
