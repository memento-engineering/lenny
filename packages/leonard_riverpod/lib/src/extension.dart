import 'package:leonard_flutter/contract.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:genesis_tree/genesis_tree.dart' as genesis;

import 'internals.dart';
import 'provider_tracker.dart';
import 'riverpod_perception.dart';

class _InvalidateTool extends LeonardTool {
  _InvalidateTool(this._c, this._o);

  final ProviderContainer _c;
  final LeonardProviderObserver _o;

  @override
  String get name => 'invalidate_provider';

  @override
  String get description =>
      'Force-refresh a Riverpod provider. provider_id is the provider name '
      'when set, otherwise the provider runtimeType, as surfaced in the '
      'riverpod observation fragment under invalidatable_providers.';

  @override
  JsonSchema get inputSchema => const JsonSchema(<String, Object?>{
    'type': 'object',
    'additionalProperties': false,
    'required': <String>['provider_id'],
    'properties': <String, Object?>{
      'provider_id': <String, Object?>{'type': 'string'},
    },
  });

  @override
  Future<ToolResult> call(Map<String, Object?> args) async {
    final id = args['provider_id'];
    if (id is! String) {
      return const ToolResult(
        ok: false,
        error: 'provider_id (string) required',
      );
    }
    final p = _o.live[id];
    if (p == null) {
      return ToolResult(ok: false, error: 'unknown provider_id: $id');
    }
    _c.invalidate(p);
    return const ToolResult(ok: true);
  }
}

/// Reference Riverpod extension for the Flutter Exploration Agent.
///
/// Hosts MUST construct a `ProviderContainer` with this extension's
/// [observer] installed (`ProviderContainer(observers: [extension.observer])`)
/// AND pass that same container to this constructor; otherwise the
/// extension will report no providers and `invalidate_provider` will be a
/// no-op.
class RiverpodLeonardExtension extends LeonardExtension
    with PerceptionExtension {
  RiverpodLeonardExtension({
    required ProviderContainer container,
    LeonardProviderObserver? observer,
  }) : _c = container,
       _o = observer ?? LeonardProviderObserver();

  final ProviderContainer _c;
  final LeonardProviderObserver _o;
  late final _InvalidateTool _tool = _InvalidateTool(_c, _o);

  /// The observer this extension uses to track providers; hosts include it
  /// in their `ProviderContainer(observers: [...])`.
  LeonardProviderObserver get observer => _o;

  @override
  String get namespace => 'riverpod';

  @override
  List<LeonardTool> get tools => <LeonardTool>[_tool];

  @override
  Future<void> initialize(ExtensionContext c) async {
    _o.tracker.setInitialized(true);
  }

  @override
  Future<BusyState> busyState() async => BusyState.idle;

  @override
  Future<void> onActionExecuted(ExecutedAction a) async {}

  @override
  Future<void> dispose() async {
    // The notifier is not disposed: the container may still report to the
    // observer, which writes it.
    _o.tracker.setInitialized(false);
    _o.clear();
  }

  @override
  genesis.Component buildPerception() =>
      genesis.StateNotifierProvider<ProviderTracker, TrackedProviders>.value(
        value: _o.tracker,
        child: const RiverpodPerception(),
      );
}
