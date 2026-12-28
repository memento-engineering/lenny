/// The Leonard *contract* extension for a native app.
///
/// A stateful, self-watching extension — the same shape as `TmuxExtension` and
/// the Flutter reference extensions: [initialize] connects the [NativeBackend]
/// and subscribes to its [NativeBackend.watch] poll loop, keeping the last
/// [NativeSnapshot] in a notifier that the mounted perception watches. A build
/// reads it **synchronously** (the pull-free build invariant), and happens when
/// a snapshot arrives and not at each observation. There is no async work at
/// observation time; the async I/O lives behind the backend seam. Tools (`tap`,
/// `enter_text`, `press`, `swipe`) resolve a selector and act through the
/// backend, then refresh the snapshot so the next observation reflects the
/// action promptly.
library;

import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:leonard_contract/leonard_contract.dart';

import 'native_backend.dart';
import 'native_perception.dart';
import 'native_snapshot.dart';

/// Wires a [NativeBackend] into Leonard as the `native` extension.
class NativeExtension extends LeonardExtension with PerceptionExtension {
  /// Observes and drives [backend].
  NativeExtension(this.backend);

  /// The backend this extension observes and drives.
  final NativeBackend backend;

  StreamSubscription<NativeSnapshot>? _sub;
  final _Snapshots _snapshots = _Snapshots();
  bool _refreshing = false;
  bool _disposed = false;

  @override
  String get namespace => 'native';

  @override
  List<LeonardTool> get tools => <LeonardTool>[
    _TapTool(this),
    _EnterTextTool(this),
    _PressTool(this),
    _SwipeTool(this),
  ];

  @override
  Future<void> initialize(ExtensionContext ctx) async {
    await backend.connect();
    _sub = backend.watch().listen(
      _show,
      // A transient poll error must not kill the host isolate; keep last-good.
      onError: (Object _) {},
      cancelOnError: false,
    );
    _show(await backend.snapshot());
  }

  /// The one way a snapshot reaches the perception. One that arrives after
  /// [dispose] is dropped, because the notifier is disposed by then.
  void _show(NativeSnapshot snapshot) {
    if (_disposed) return;
    _snapshots.show(snapshot);
  }

  @override
  Component buildPerception() =>
      StateNotifierProvider<
        StateNotifier<NativeSnapshot?>,
        NativeSnapshot?
      >.value(value: _snapshots, child: const NativePerception());

  @override
  Future<BusyState> busyState() async => BusyState.idle;

  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _sub?.cancel();
    _sub = null;
    if (_snapshots.mounted) _snapshots.dispose();
    await backend.close();
  }

  /// Force-refresh the cache now (after a mutating tool), so the next
  /// observation reflects the tap/text without waiting for a poll tick. No-op
  /// after dispose; swallows transient failures to keep the last-good snapshot.
  Future<void> refreshNow() async {
    if (_disposed || _refreshing) return;
    _refreshing = true;
    try {
      _show(await backend.snapshot());
    } on Object {
      // Keep the last good snapshot on a transient gather failure.
    } finally {
      _refreshing = false;
    }
  }

  /// Shared selector resolution: builds a [NativeSelector] from the tool args
  /// and delegates to [NativeBackend.resolve], which walks the chain
  /// resource-id (Android only) -> a11y-id -> label -> xpath -> rect-center.
  /// iOS and macOS begin at a11y-id. After [dispose] it resolves without a
  /// cached snapshot.
  Future<NativeTarget?> resolveTarget(Map<String, Object?> args) {
    final NativeSelector sel = NativeSelector(
      resourceId: args['resource-id'] as String?,
      a11yId: args['id'] as String?,
      label: args['label'] as String?,
      xpath: args['xpath'] as String?,
      rect: (args['rect'] as List?)?.cast<int>(),
    );
    return backend.resolve(sel, _disposed ? null : _snapshots.last);
  }
}

/// Holds the last snapshot, and null until the first one has arrived.
final class _Snapshots extends StateNotifier<NativeSnapshot?> {
  _Snapshots() : super(null);

  /// The last snapshot, for a tool that resolves a selector.
  NativeSnapshot? get last => state;

  /// Has the perception show [snapshot] from the next observation on.
  void show(NativeSnapshot snapshot) => state = snapshot;
}

/// Shared selector-arg schema properties for the three selector-based tools.
const Map<String, Object?> _selectorProps = <String, Object?>{
  'resource-id': <String, Object?>{
    'type': 'string',
    'description': 'Android resource-id (tier 1; skipped on iOS and macOS)',
  },
  'id': <String, Object?>{
    'type': 'string',
    'description': 'a11y identifier (Android tier 2; iOS/macOS tier 1)',
  },
  'label': <String, Object?>{
    'type': 'string',
    'description': 'visible label (Android tier 3; iOS/macOS tier 2)',
  },
  'xpath': <String, Object?>{
    'type': 'string',
    'description':
        "XPath, e.g. //XCUIElementTypeTextField[@name='Email address'] "
        '(Android tier 4; iOS/macOS tier 3)',
  },
  'rect': <String, Object?>{
    'type': 'array',
    'items': <String, Object?>{'type': 'integer'},
    'description':
        '[l,t,r,b]; taps the center '
        '(Android tier 5; iOS/macOS tier 4, last resort)',
  },
};

class _TapTool extends LeonardTool {
  _TapTool(this._ext);

  final NativeExtension _ext;

  @override
  String get name => 'tap';

  @override
  String get description =>
      'Tap a native element. Resolve it by Android resource-id, a11y id, '
      'label, XPath, or rect '
      '(tried in that order; the winning tier is reported as `via`).';

  @override
  JsonSchema get inputSchema => const JsonSchema(<String, Object?>{
    'type': 'object',
    'properties': _selectorProps,
    'additionalProperties': false,
  });

  @override
  Future<ToolResult> call(Map<String, Object?> args) async {
    final NativeTarget? t = await _ext.resolveTarget(args);
    if (t == null) {
      return const ToolResult(ok: false, error: 'no element matched selector');
    }
    try {
      await _ext.backend.tap(t);
    } on NativeException catch (e) {
      return ToolResult(ok: false, error: e.message);
    }
    await _ext.refreshNow();
    return ToolResult(ok: true, value: <String, Object?>{'via': t.via});
  }
}

class _EnterTextTool extends LeonardTool {
  _EnterTextTool(this._ext);

  final NativeExtension _ext;

  @override
  String get name => 'enter_text';

  @override
  String get description =>
      'Clear and type text into a native field. Mobile backends dismiss the '
      'keyboard when supported. '
      'Returns the element-type-derived `masked` flag and the `readback` '
      'value (a secure field reads back masked bullets, never plaintext).';

  @override
  JsonSchema get inputSchema => const JsonSchema(<String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      ..._selectorProps,
      'text': <String, Object?>{'type': 'string'},
    },
    'required': <String>['text'],
    'additionalProperties': false,
  });

  @override
  Future<ToolResult> call(Map<String, Object?> args) async {
    final Object? text = args['text'];
    if (text is! String) {
      return const ToolResult(ok: false, error: 'text is required');
    }
    final NativeTarget? t = await _ext.resolveTarget(args);
    if (t == null) {
      return const ToolResult(ok: false, error: 'no element matched selector');
    }
    NativeTarget target = t;
    ({String readback, bool masked}) result;
    try {
      result = await _ext.backend.enterText(target, text);
    } on NativeException catch (error) {
      if (error.code != NativeException.fieldObscuredCode) {
        return ToolResult(ok: false, error: error.message);
      }
      try {
        await _ext.backend.press('dismiss_overlay');
      } on NativeException {
        return ToolResult(ok: false, error: error.message);
      }
      await _ext.refreshNow();
      final NativeTarget? freshTarget = await _ext.resolveTarget(args);
      if (freshTarget == null) {
        return const ToolResult(
          ok: false,
          error: 'element disappeared after obstruction dismissal',
        );
      }
      target = freshTarget;
      try {
        result = await _ext.backend.enterText(target, text);
      } on NativeException catch (retryError) {
        return ToolResult(ok: false, error: retryError.message);
      }
    }
    await _ext.refreshNow();
    return ToolResult(
      ok: true,
      value: <String, Object?>{
        'via': target.via,
        'readback': result.readback,
        'masked': result.masked,
      },
    );
  }
}

class _PressTool extends LeonardTool {
  _PressTool(this._ext);

  final NativeExtension _ext;

  @override
  String get name => 'press';

  @override
  String get description =>
      'Issue a logical key press. Shared by iOS, Android, and macOS: '
      'enter/return/done. iOS and Android: consent_accept/alert_dismiss '
      '(consent_accept accepts the open system alert, e.g. the iOS sign-in '
      'consent; alert_dismiss dismisses it, e.g. the Save Password prompt; '
      'Android refuses both on a permission dialog). Android-only: back. An '
      'unrecognized key is a structured error.';

  @override
  JsonSchema get inputSchema => const JsonSchema(<String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'key': <String, Object?>{'type': 'string'},
    },
    'required': <String>['key'],
    'additionalProperties': false,
  });

  @override
  Future<ToolResult> call(Map<String, Object?> args) async {
    final Object? key = args['key'];
    if (key is! String || key.isEmpty) {
      return const ToolResult(ok: false, error: 'key is required');
    }
    try {
      await _ext.backend.press(key);
    } on NativeException catch (e) {
      return ToolResult(ok: false, error: e.message);
    }
    await _ext.refreshNow();
    return ToolResult(ok: true, value: <String, Object?>{'key': key});
  }
}

class _SwipeTool extends LeonardTool {
  _SwipeTool(this._ext);

  final NativeExtension _ext;

  @override
  String get name => 'swipe';

  @override
  String get description =>
      'Swipe from one point to another (each [x,y] ints). Optional '
      'duration_ms (default 300).';

  @override
  JsonSchema get inputSchema => const JsonSchema(<String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'from': <String, Object?>{
        'type': 'array',
        'items': <String, Object?>{'type': 'integer'},
        'description': '[x,y] start point',
      },
      'to': <String, Object?>{
        'type': 'array',
        'items': <String, Object?>{'type': 'integer'},
        'description': '[x,y] end point',
      },
      'duration_ms': <String, Object?>{'type': 'integer'},
    },
    'required': <String>['from', 'to'],
    'additionalProperties': false,
  });

  @override
  Future<ToolResult> call(Map<String, Object?> args) async {
    final List<int>? from = (args['from'] as List?)?.cast<int>();
    final List<int>? to = (args['to'] as List?)?.cast<int>();
    if (from == null || from.length != 2 || to == null || to.length != 2) {
      return const ToolResult(
        ok: false,
        error: 'from and to must each be a 2-int [x,y] array',
      );
    }
    final NativeSwipe gesture = NativeSwipe(
      fromX: from[0],
      fromY: from[1],
      toX: to[0],
      toY: to[1],
      durationMs: args['duration_ms'] as int? ?? 300,
    );
    try {
      await _ext.backend.swipe(gesture);
    } on NativeException catch (e) {
      return ToolResult(ok: false, error: e.message);
    }
    await _ext.refreshNow();
    return ToolResult(ok: true, value: <String, Object?>{});
  }
}
