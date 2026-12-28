import 'dart:async';

import 'extension.dart';
import 'extension_context.dart';
import 'perception_extension.dart';
import 'strike_counter.dart';
import 'types.dart';

const int _strikeLimit = 3;

/// Per-method discriminator used by the exception-isolation guard.
enum _Method { busyState, onActionExecuted }

/// Internal bookkeeping wrapper around a registered extension.
class _Entry {
  _Entry(this.plugin, this.context);

  final LeonardExtension plugin;
  final ExtensionContext context;

  /// Set when [LeonardExtension.initialize] threw. Short-circuits every
  /// subsequent dispatch (PRD §17).
  bool initFailed = false;

  /// Consecutive failure policy, per dispatched method.
  final Map<_Method, StrikeCounter> strikeCounters = <_Method, StrikeCounter>{
    _Method.busyState: StrikeCounter(limit: _strikeLimit),
    _Method.onActionExecuted: StrikeCounter(limit: _strikeLimit),
  };
}

/// Registry that owns extension lifecycle dispatch for the host binding.
///
/// Enforces:
/// - namespace shape (`^[a-z][a-z0-9_]*$`) and uniqueness,
/// - mandatory `<namespace>.<tool>` prefixing and bare-token tool names,
/// - registration-order preservation across every dispatch,
/// - per-method exception isolation with three-strike tripping
///   (PRD §17).
///
/// Diagnostics are emitted through the injected [logger] (the Flutter host
/// passes `debugPrint`); pure-Dart hosts may pass `print` or a no-op.
class ExtensionRegistry {
  ExtensionRegistry({void Function(String message)? logger})
    : _log = logger ?? _noop;

  final void Function(String message) _log;
  static void _noop(String _) {}

  final List<_Entry> _entries = <_Entry>[];
  bool _finalized = false;
  static final RegExp _nsRe = RegExp(r'^[a-z][a-z0-9_]*$');

  /// Extension namespaces in registration order (post de-duplication).
  ///
  /// The handshake lists the same names in the same order, and over that list
  /// the agent shares its extension budget.
  List<String> get namespaces => List<String>.unmodifiable(<String>[
    for (final _Entry e in _entries) e.plugin.namespace,
  ]);

  /// Extension manifest: ordered `(namespace, bare tool names)` records,
  /// one per registered extension (post de-duplication).
  ///
  /// Retained as the names-only view for existing callers. Handshake writers
  /// use [handshakeManifest] so tool descriptions and schemas cross the wire.
  /// Does not finalize the registry.
  List<({String namespace, List<String> tools})> get manifest =>
      List<({String namespace, List<String> tools})>.unmodifiable(
        <({String namespace, List<String> tools})>[
          for (final _Entry e in _entries)
            (
              namespace: e.plugin.namespace,
              tools: List<String>.unmodifiable(
                e.plugin.tools.map((LeonardTool t) => t.name),
              ),
            ),
        ],
      );

  /// Handshake manifest carrying each registered tool's device-owned
  /// description and raw input schema alongside the legacy bare-name list.
  ///
  /// Entries and tools preserve registration order. [manifest] remains the
  /// names-only public view for callers that do not serialize a handshake.
  /// Reading this getter does not finalize the registry.
  List<
    ({
      String namespace,
      List<String> tools,
      List<Map<String, Object?>> toolDescriptors,
    })
  >
  get handshakeManifest =>
      List<
        ({
          String namespace,
          List<String> tools,
          List<Map<String, Object?>> toolDescriptors,
        })
      >.unmodifiable(<
        ({
          String namespace,
          List<String> tools,
          List<Map<String, Object?>> toolDescriptors,
        })
      >[
        for (final _Entry e in _entries)
          (
            namespace: e.plugin.namespace,
            tools: List<String>.unmodifiable(
              e.plugin.tools.map((LeonardTool t) => t.name),
            ),
            toolDescriptors: List<Map<String, Object?>>.unmodifiable(
              <Map<String, Object?>>[
                for (final LeonardTool tool in e.plugin.tools)
                  Map<String, Object?>.unmodifiable(<String, Object?>{
                    'name': tool.name,
                    'description': tool.description,
                    'inputSchema': tool.inputSchema.raw,
                  }),
              ],
            ),
          ),
      ]);

  /// All registered extensions, in registration order. A host reads them once,
  /// when it mounts its observation tree, and takes the perception of each that
  /// is a [PerceptionExtension].
  List<LeonardExtension> get extensions => List<LeonardExtension>.unmodifiable(
    <LeonardExtension>[for (final _Entry e in _entries) e.plugin],
  );

  /// Register [p]. Order is preserved across every dispatch.
  ///
  /// Throws [StateError] if [mergedTools]/[finalize] has already run.
  /// Throws [ArgumentError] if the namespace fails the `^[a-z][a-z0-9_]*$`
  /// regex. Throws [StateError] on a duplicate namespace.
  void register(LeonardExtension p) {
    if (_finalized) {
      throw StateError('ExtensionRegistry already finalized');
    }
    if (!_nsRe.hasMatch(p.namespace)) {
      throw ArgumentError.value(
        p.namespace,
        'namespace',
        r'must match ^[a-z][a-z0-9_]*$',
      );
    }
    for (final e in _entries) {
      if (e.plugin.namespace == p.namespace) {
        throw StateError('duplicate extension namespace: ${p.namespace}');
      }
    }
    _entries.add(_Entry(p, ExtensionContext(namespace: p.namespace)));
  }

  /// Compute the merged tool list keyed by fully-qualified name.
  ///
  /// Tool names must be bare tokens (no `.`); the registry prefixes each
  /// with the owning extension's namespace. Throws [ArgumentError] for a
  /// dotted tool name and [StateError] for a collision (intra- or
  /// inter-extension).
  Map<String, LeonardTool> mergedTools() {
    final out = <String, LeonardTool>{};
    for (final e in _entries) {
      for (final t in e.plugin.tools) {
        if (t.name.contains('.')) {
          throw ArgumentError.value(
            t.name,
            'tool.name',
            'must be bare token (no ".")',
          );
        }
        final fq = '${e.plugin.namespace}.${t.name}';
        if (out.containsKey(fq)) {
          throw StateError('tool name collision: $fq');
        }
        out[fq] = t;
      }
    }
    _finalized = true;
    return Map.unmodifiable(out);
  }

  /// Alias for [mergedTools].
  Map<String, LeonardTool> finalize() => mergedTools();

  /// Call [LeonardExtension.initialize] on every registered extension in
  /// registration order. Failures are logged and mark the extension as
  /// failed; the call never rethrows.
  Future<void> initializeAll() async {
    for (final e in _entries) {
      try {
        await e.plugin.initialize(e.context);
      } catch (err, st) {
        e.initFailed = true;
        _log(
          '[Leonard] extension ${e.plugin.namespace} initialize failed: '
          '$err\n$st',
        );
      }
    }
  }

  /// Dispatch [busyState] across every extension whose method is not tripped,
  /// in registration order. Failures yield [BusyState.idle] for the affected
  /// extension.
  Future<List<MapEntry<String, BusyState>>> busyStateAll() async {
    final out = <MapEntry<String, BusyState>>[];
    for (final e in _entries) {
      final state = await _guard<BusyState>(
        e,
        _Method.busyState,
        () => e.plugin.busyState(),
        BusyState.idle,
      );
      out.add(MapEntry(e.plugin.namespace, state));
    }
    return out;
  }

  /// Dispatch [onActionExecuted] across every extension whose method is not
  /// tripped, in registration order.
  Future<void> onActionExecutedAll(ExecutedAction action) async {
    for (final e in _entries) {
      await _guard<void>(
        e,
        _Method.onActionExecuted,
        () => e.plugin.onActionExecuted(action),
        null,
      );
    }
  }

  /// Call [LeonardExtension.dispose] on every registered extension in
  /// registration order. Each call is exception-isolated; every extension
  /// is disposed even if earlier ones throw.
  Future<void> disposeAll() async {
    for (final e in _entries) {
      try {
        await e.plugin.dispose();
      } catch (err, st) {
        _log(
          '[Leonard] extension ${e.plugin.namespace} dispose threw: '
          '$err\n$st',
        );
      }
    }
  }

  /// Run [body] under the per-method exception-isolation guard. Returns
  /// [fallback] when the entry is `initFailed`, the method is tripped, or
  /// [body] throws. Tracks consecutive failures and emits a single auto-disable
  /// log line when the third consecutive failure occurs.
  Future<R> _guard<R>(
    _Entry e,
    _Method m,
    Future<R> Function() body,
    R fallback,
  ) async {
    final StrikeCounter strikeCounter = e.strikeCounters[m]!;
    if (e.initFailed || strikeCounter.isTripped) return fallback;
    try {
      final r = await body();
      strikeCounter.recordSuccess();
      return r;
    } catch (err, st) {
      strikeCounter.recordFailure();
      _log(
        '[Leonard] extension ${e.plugin.namespace} ${m.name} threw: '
        '$err\n$st',
      );
      if (strikeCounter.isTripped) {
        _log(
          '[Leonard] extension ${e.plugin.namespace} auto-disabled after '
          '${strikeCounter.limit} failures in ${m.name}',
        );
      }
      return fallback;
    }
  }
}
