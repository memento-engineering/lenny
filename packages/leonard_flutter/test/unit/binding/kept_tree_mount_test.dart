/// When the binding mounts its observation tree, what a stand-in for `core`
/// shows in it, and that the teardown takes it down.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:genesis_tree/data.dart' as genesis;
import 'package:genesis_tree/genesis_tree.dart' as genesis;
import 'package:leonard_flutter/contract.dart';
import 'package:leonard_flutter/leonard_flutter.dart';

/// Stands in for `core` with a perception of its own.
class _StandInCore extends _Extension {
  _StandInCore() : super('core');

  /// Whether it shows nothing.
  bool isEmpty = false;

  @override
  genesis.Component buildPerception() => _StandInCorePerception(this);
}

class _StandInCorePerception extends genesis.StatelessComponent {
  const _StandInCorePerception(this.extension);

  final _StandInCore extension;

  @override
  genesis.Component build(genesis.BuildContext context) {
    context.watch<ObservationTime>();
    if (extension.isEmpty) return const genesis.Fragment();
    return const genesis.Node(
      'core',
      children: <genesis.Component>[
        genesis.JsonData('semantics', <Object?>[]),
        genesis.Field('stand_in', true),
      ],
    );
  }
}

/// Its `initialize` waits for [gate], and its [State] is counted.
class _Gated extends _Extension {
  _Gated() : super('gated');

  final Completer<void> gate = Completer<void>();
  int inits = 0;
  int disposals = 0;

  @override
  Future<void> initialize(ExtensionContext ctx) => gate.future;

  @override
  genesis.Component buildPerception() => _GatedPerception(this);
}

class _GatedPerception extends genesis.StatefulComponent {
  const _GatedPerception(this.extension);

  final _Gated extension;

  @override
  genesis.State<_GatedPerception> createState() => _GatedState();
}

class _GatedState extends genesis.State<_GatedPerception> {
  @override
  void initState() {
    super.initState();
    component.extension.inits++;
  }

  @override
  void dispose() {
    component.extension.disposals++;
    super.dispose();
  }

  @override
  genesis.Component build(genesis.BuildContext context) => const genesis.Node(
    'gated',
    children: <genesis.Component>[genesis.Field('ready', true)],
  );
}

abstract class _Extension extends LeonardExtension with PerceptionExtension {
  _Extension(this.namespace);

  @override
  final String namespace;
  @override
  List<LeonardTool> get tools => const <LeonardTool>[];
  @override
  Future<void> initialize(ExtensionContext ctx) async {}
  @override
  Future<BusyState> busyState() async => BusyState.idle;
  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}
  @override
  Future<void> dispose() async {}
}

void main() {
  late LeonardBinding binding;
  final _StandInCore core = _StandInCore();
  final _Gated gated = _Gated();

  setUpAll(() {
    binding = LeonardBinding.ensureInitialized(
      extensions: <LeonardExtension>[gated, core],
      installCoreExtension: false,
    )!;
    binding.debugSetPolicyLoopSeamsForTesting(
      waitForFrame: () async {},
      nowMs: () => 100,
    );
  });

  // Each test opens the gate when it is still closed, so each runs alone.
  void openGate() {
    if (!gated.gate.isCompleted) gated.gate.complete();
  }

  Future<Map<String, Object?>> observe({String? since}) async =>
      (jsonDecode(
                await binding.invokeServiceExtension(
                  'ext.leonard.core.get_stable_observation',
                  <String, String>{
                    'actionRelativeBudgetMs': '1',
                    'since': ?since,
                  },
                ),
              )
              as Map<String, Object?>)['value']!
          as Map<String, Object?>;

  const Map<String, Object?> gatedFragment = <String, Object?>{'ready': true};

  test(
    'an observation asked for before extensionsReady waits for it',
    () async {
      bool answered = false;
      final Future<Map<String, Object?>> early = observe().whenComplete(
        () => answered = true,
      );
      await pumpEventQueue();
      expect(answered, isFalse);
      expect(gated.inits, 0);

      openGate();

      expect((await early)['document'], containsPair('gated', gatedFragment));
      expect(gated.inits, 1);
    },
  );

  test('a stand-in core that is a PerceptionExtension shows its own '
      'members', () async {
    openGate();

    final Map<String, Object?> obs = await observe();

    expect(obs.keys, <String>['revision', 'document', 'stability']);
    final Map<String, Object?> document =
        obs['document']! as Map<String, Object?>;
    // The core is first, though the stand-in was registered last.
    expect(document.keys, <String>['core', 'gated']);
    final Map<String, Object?> shown =
        document['core']! as Map<String, Object?>;
    expect(shown.keys, <String>['semantics', 'stand_in']);
    expect(shown['stand_in'], isTrue);
    expect(document['gated'], gatedFragment);
  });

  test('a stand-in core that shows no semantics fails the request', () async {
    openGate();
    addTearDown(() => core.isEmpty = false);

    core.isEmpty = true;
    await expectLater(observe(), throwsStateError);

    core.isEmpty = false;
    final Map<String, Object?> obs = await observe();
    expect(obs['document'], <String, Object?>{
      'core': <String, Object?>{'semantics': <Object?>[], 'stand_in': true},
      'gated': gatedFragment,
    });
  });

  test('a request that names its revision fails too when the core shows no '
      'semantics', () async {
    openGate();
    addTearDown(() => core.isEmpty = false);
    final Object? held = (await observe())['revision'];

    core.isEmpty = true;
    await expectLater(observe(since: '$held'), throwsStateError);

    core.isEmpty = false;
    final Map<String, Object?> obs = await observe(since: '$held');
    expect(obs.keys, <String>['revision', 'base', 'changes', 'stability']);
    expect(obs['base'], held);
    // The core left and came back, as it was at that revision.
    expect(obs['changes'], isList);
  });

  // Last: it takes the binding down.
  test('the teardown disposes a mounted State once', () async {
    openGate();
    await observe();
    expect(gated.inits, 1);
    expect(gated.disposals, 0);

    await LeonardBinding.debugReset();

    expect(gated.disposals, 1);
    await expectLater(observe(), throwsStateError);
    expect(gated.disposals, 1);
  });
}
