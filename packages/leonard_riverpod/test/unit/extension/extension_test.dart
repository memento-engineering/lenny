import 'package:leonard_flutter/contract.dart';
import 'package:leonard_riverpod/leonard_riverpod.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genesis_tree/genesis_tree.dart' as genesis;

/// Build an extension whose observer is installed on its container.
({RiverpodLeonardExtension extension, ProviderContainer container}) wired() {
  final observer = LeonardProviderObserver();
  final container = ProviderContainer(observers: <ProviderObserver>[observer]);
  final extension = RiverpodLeonardExtension(
    container: container,
    observer: observer,
  );
  return (extension: extension, container: container);
}

/// Reads [extension] once through an [ObservationTree], as a host does. Null when
/// it shows nothing, and a failure of the test when anything was logged.
Map<String, Object?>? harvestOrNull(RiverpodLeonardExtension extension) {
  final List<String> logged = <String>[];
  final ObservationTree tree = ObservationTree(
    sources: <String, genesis.Component Function()>{
      'riverpod': extension.buildPerception,
    },
    log: logged.add,
  );
  try {
    final Map<String, Object?>? fragment = tree.read()['riverpod'];
    expect(logged, isEmpty);
    return fragment;
  } finally {
    tree.dispose();
  }
}

Map<String, Object?> harvest(RiverpodLeonardExtension extension) =>
    harvestOrNull(extension)!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ExtensionContext ctx() => ExtensionContext(namespace: 'riverpod');

  test('namespace + tool name', () {
    final w = wired();
    addTearDown(w.container.dispose);
    expect(w.extension.namespace, 'riverpod');
    expect(w.extension.tools.single.name, 'invalidate_provider');
    final schema = w.extension.tools.single.inputSchema.raw;
    expect(schema['type'], 'object');
    expect(schema['additionalProperties'], false);
    expect(schema['required'], <String>['provider_id']);
    expect((schema['properties'] as Map)['provider_id'], <String, Object?>{
      'type': 'string',
    });
    expect(w.extension.tools.single.description, contains('provider_id'));
  });

  test('shows nothing before initialize, though a provider is live', () async {
    final counter = StateProvider<int>((r) => 0, name: 'counter');
    final w = wired();
    addTearDown(w.container.dispose);
    expect(w.container.read(counter), 0);
    expect(harvestOrNull(w.extension), isNull);

    await w.extension.initialize(ctx());
    expect(harvest(w.extension)['invalidatable_providers'], <String>[
      'counter',
    ]);
  });

  test('shows nothing when the container is empty', () async {
    final w = wired();
    addTearDown(w.container.dispose);
    await w.extension.initialize(ctx());
    expect(harvestOrNull(w.extension), isNull);
  });

  test(
    'a provider change is in recent_state_changes at the next read',
    () async {
      final counter = StateProvider<int>((r) => 0, name: 'counter');
      final w = wired();
      addTearDown(w.container.dispose);
      await w.extension.initialize(ctx());
      expect(w.container.read(counter), 0);
      final List<String> logged = <String>[];
      final ObservationTree tree = ObservationTree(
        sources: <String, genesis.Component Function()>{
          'riverpod': w.extension.buildPerception,
        },
        log: logged.add,
      );
      addTearDown(tree.dispose);

      expect(tree.read()['riverpod']!['recent_state_changes'], isEmpty);

      w.container.read(counter.notifier).state = 1;

      expect(tree.read()['riverpod']!['recent_state_changes'], <Object?>[
        <String, Object?>{'provider_id': 'counter', 'at_turn': 0},
      ]);
      expect(logged, isEmpty);
    },
  );

  test('lists live providers, records change, and tool invalidates', () async {
    final counter = StateProvider<int>((r) => 0, name: 'counter');
    final w = wired();
    addTearDown(w.container.dispose);
    await w.extension.initialize(ctx());
    // Trigger didAddProvider.
    expect(w.container.read(counter), 0);
    // Trigger didUpdateProvider.
    w.container.read(counter.notifier).state = 1;

    final frag = harvest(w.extension);
    expect(frag['invalidatable_providers'], contains('counter'));
    final ch = frag['recent_state_changes'] as List;
    expect(
      ch.any(
        (e) => (e as Map)['provider_id'] == 'counter' && e['at_turn'] == 0,
      ),
      isTrue,
    );

    final res = await w.extension.tools.single.call(<String, Object?>{
      'provider_id': 'counter',
    });
    expect(res.ok, isTrue);
  });

  test('tool reports unknown provider_id and bad input', () async {
    final w = wired();
    addTearDown(w.container.dispose);
    await w.extension.initialize(ctx());

    final missing = await w.extension.tools.single.call(
      const <String, Object?>{},
    );
    expect(missing.ok, isFalse);
    expect(missing.error, contains('provider_id'));

    final unknown = await w.extension.tools.single.call(const <String, Object?>{
      'provider_id': 'nope',
    });
    expect(unknown.ok, isFalse);
    expect(unknown.error, contains('unknown provider_id'));
  });

  test('busyState idle + onActionExecuted no-op + dispose clears', () async {
    final counter = StateProvider<int>((r) => 0, name: 'counter');
    final w = wired();
    addTearDown(w.container.dispose);
    await w.extension.initialize(ctx());
    expect(w.container.read(counter), 0);
    expect((await w.extension.busyState()).isBusy, isFalse);
    await w.extension.onActionExecuted(
      const ExecutedAction(
        toolName: 'core.tap',
        args: <String, Object?>{},
        result: ToolResult(ok: true),
      ),
    );
    await w.extension.dispose();
    expect(harvestOrNull(w.extension), isNull);
    expect(w.extension.observer.live, isEmpty);
  });
}
