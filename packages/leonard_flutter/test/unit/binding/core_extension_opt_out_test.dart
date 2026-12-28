/// Tests for the `installCoreExtension` opt-out seam on
/// [LeonardBinding.ensureInitialized].
///
/// When `installCoreExtension: false`, the binding skips constructing and
/// registering the host-owned [CoreExtension], freeing the `core`
/// namespace for a caller-supplied stand-in. This is the seam the
/// agent dogfood harness uses so the loop can exercise the full tool
/// surface (including `core.*`) without booting a real widget tree.
library;

import 'dart:convert';

import 'package:leonard_flutter/contract.dart';
import 'package:leonard_flutter/leonard_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

class _UserCoreExtension extends LeonardExtension {
  _UserCoreExtension();
  @override
  String get namespace => 'core';
  @override
  List<LeonardTool> get tools => <LeonardTool>[_NoopTool()];
  @override
  Future<void> initialize(ExtensionContext ctx) async {}
  @override
  Future<BusyState> busyState() async => BusyState.idle;
  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}
  @override
  Future<void> dispose() async {}
}

class _NoopTool extends LeonardTool {
  @override
  String get name => 'noop';
  @override
  String get description => 'test stand-in';
  @override
  JsonSchema get inputSchema =>
      const JsonSchema(<String, Object?>{'type': 'object'});
  @override
  Future<ToolResult> call(Map<String, Object?> args) async =>
      ToolResult(ok: true, value: args);
}

void main() {
  late LeonardBinding binding;

  setUpAll(() {
    binding = LeonardBinding.ensureInitialized(
      extensions: <LeonardExtension>[_UserCoreExtension()],
      installCoreExtension: false,
    )!;
    binding.debugSetPolicyLoopSeamsForTesting(
      waitForFrame: () async {},
      nowMs: () => 100,
    );
  });

  tearDownAll(() async => LeonardBinding.debugReset());

  test('installCoreExtension: false allows a user "core" extension and omits '
      'the real core tool surface', () async {
    // Extension initialization runs in a microtask; wait for it before
    // inspecting the merged tool map.
    await binding.extensionsReady;

    final Map<String, LeonardTool> merged = binding.extensionRegistry
        .mergedTools();
    expect(
      merged.keys,
      contains('core.noop'),
      reason: 'user "core" extension tool must register',
    );
    expect(
      merged.keys,
      isNot(contains('core.tap')),
      reason: 'real CoreExtension tools must NOT be registered',
    );
    expect(
      merged.keys,
      isNot(contains('core.done')),
      reason: 'real CoreExtension tools must NOT be registered',
    );
  });

  test('the reply keeps the core members without CoreExtension', () async {
    binding.debugAppendError('an error in the ring', null);

    final String body = await binding.invokeServiceExtension(
      'ext.leonard.core.get_stable_observation',
      const <String, String>{'actionRelativeBudgetMs': '1'},
    );
    final Map<String, Object?> obs =
        (jsonDecode(body) as Map<String, Object?>)['value']!
            as Map<String, Object?>;

    expect(obs.keys, <String>['revision', 'document', 'stability']);
    final Map<String, Object?> document =
        obs['document']! as Map<String, Object?>;
    expect(document.keys, <String>['core']);
    final Map<String, Object?> core = document['core']! as Map<String, Object?>;
    expect(core.keys, <String>['semantics', 'route_layers', 'errors']);
    expect(core['semantics'], isA<List<Object?>>());
    expect(core['route_layers'], isA<List<Object?>>());
    expect(
      ((core['errors']! as List<Object?>).single!
          as Map<String, Object?>)['message'],
      'an error in the ring',
    );
  });
}
