/// Pins what one observation builds of the Riverpod perception, and what a
/// reader is told changed.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart' as genesis;
import 'package:leonard_flutter/contract.dart';
import 'package:leonard_riverpod/leonard_riverpod.dart';

const String _providers = '/riverpod/invalidatable_providers';
const String _changes = '/riverpod/recent_state_changes';

/// Keeps the elements each flush built because they were dirty.
final class _RecordingOwner extends genesis.BuildOwner {
  final List<genesis.Element> rebuilt = <genesis.Element>[];

  @override
  List<genesis.Element> flush() {
    final List<genesis.Element> built = super.flush();
    rebuilt.addAll(built);
    return built;
  }
}

/// What one observation built beneath the document, what it changed in the
/// document, and what the document then shows.
typedef _Observation = ({
  List<genesis.Component> built,
  List<DataChange> changes,
  Object? shown,
});

/// Mounts the perception of an extension as a host does: under a document, and
/// under a clock that ticks at each observation. Only [observe] runs a frame.
final class _View {
  _View(RiverpodLeonardExtension extension) {
    binding = genesis.TreeBinding(owner: owner)..framesEnabled = false;
    binding.attachRoot(
      genesis.StateNotifierProvider<ObservationClock, ObservationTime>.value(
        value: clock,
        child: Document(painter: painter, child: extension.buildPerception()),
      ),
    );
    addTearDown(() {
      binding.dispose();
      clock.dispose();
    });
  }

  final _RecordingOwner owner = _RecordingOwner();
  final ChangePainter painter = ChangePainter();
  final ObservationClock clock = ObservationClock(DateTime.now);
  late final genesis.TreeBinding binding;

  _Observation observe() {
    final Map<genesis.Element, genesis.Component> before = _mounted();
    owner.rebuilt.clear();
    clock.tick();
    binding.pump();
    final Set<genesis.Element> rebuilt = Set<genesis.Element>.identity()
      ..addAll(owner.rebuilt);
    return (
      // A flush lists only what was dirty. What a parent built has another
      // component than before, and what is new had none.
      built: <genesis.Component>[
        for (final MapEntry<genesis.Element, genesis.Component>(
              key: element,
              value: component,
            )
            in _mounted().entries)
          if (rebuilt.contains(element) ||
              !identical(before[element], component))
            component,
      ],
      changes: painter.take().entries,
      shown: painter.current?.toJson(),
    );
  }

  // The component of every element beneath the document.
  Map<genesis.Element, genesis.Component> _mounted() {
    final Map<genesis.Element, genesis.Component> found =
        Map<genesis.Element, genesis.Component>.identity();
    void visit(genesis.Element element, {required bool beneath}) {
      if (beneath) found[element] = element.component;
      final bool below = beneath || element.component is Document;
      element.visitChildren(
        (genesis.Element child) => visit(child, beneath: below),
      );
    }

    visit(binding.rootElement!, beneath: false);
    return found;
  }
}

({RiverpodLeonardExtension extension, ProviderContainer container}) _wired() {
  final LeonardProviderObserver observer = LeonardProviderObserver();
  final ProviderContainer container = ProviderContainer(
    observers: <ProviderObserver>[observer],
  );
  addTearDown(container.dispose);
  return (
    extension: RiverpodLeonardExtension(
      container: container,
      observer: observer,
    ),
    container: container,
  );
}

StateProvider<int> _named(String name) =>
    StateProvider<int>((Ref ref) => 0, name: name);

Map<String, Object?> _change(String id, {int atTurn = 0}) => <String, Object?>{
  'provider_id': id,
  'at_turn': atTurn,
};

/// Expects that [built] holds one state change and nothing of another one.
void _expectOneChangeBuilt(List<genesis.Component> built, String id) {
  expect(
    built.whereType<Node>().where((Node node) => node.name == 'change'),
    hasLength(1),
  );
  expect(
    built.whereType<Field>().map((Field field) => (field.name, field.value)),
    unorderedEquals(<(String, Object?)>[('provider_id', id), ('at_turn', 0)]),
  );
}

void main() {
  final ExtensionContext ctx = ExtensionContext(namespace: 'riverpod');

  test('an observation before which nothing changed builds nothing', () async {
    final w = _wired();
    await w.extension.initialize(ctx);
    final StateProvider<int> counter = _named('counter');
    w.container.read(counter);
    w.container.read(counter.notifier).state++;
    final _View view = _View(w.extension);
    final Map<String, Object?> shown = <String, Object?>{
      'invalidatable_providers': <Object?>['counter'],
      'recent_state_changes': <Object?>[_change('counter')],
    };
    expect(view.observe().shown, shown);

    final _Observation next = view.observe();

    expect(next.built, isEmpty);
    expect(next.changes, isEmpty);
    expect(next.shown, shown);
  });

  test('a state change is one insertion and builds no other change', () async {
    final w = _wired();
    await w.extension.initialize(ctx);
    final StateProvider<int> counter = _named('counter');
    final StateProvider<int> other = _named('other');
    w.container.read(counter);
    w.container.read(other);
    w.container.read(counter.notifier).state++;
    final _View view = _View(w.extension)..observe();

    w.container.read(other.notifier).state++;
    final _Observation next = view.observe();

    final DataInserted inserted = next.changes.single as DataInserted;
    expect(inserted.parentPointer, _changes);
    expect(inserted.index, 1);
    expect(inserted.datum.toJson(), _change('other'));
    _expectOneChangeBuilt(next.built, 'other');
  });

  test('the seventeenth change also removes the oldest', () async {
    final w = _wired();
    await w.extension.initialize(ctx);
    final StateProvider<int> first = _named('first');
    final StateProvider<int> counter = _named('counter');
    w.container.read(first);
    w.container.read(counter);
    w.container.read(first.notifier).state++;
    for (int i = 0; i < 15; i++) {
      w.container.read(counter.notifier).state++;
    }
    final _View view = _View(w.extension)..observe();

    w.container.read(counter.notifier).state++;
    final _Observation next = view.observe();

    expect(next.changes, hasLength(2));
    final DataRemoved removed = next.changes.first as DataRemoved;
    expect(removed.parentPointer, _changes);
    expect(removed.index, 0);
    expect(removed.datum.toJson(), _change('first'));
    final DataInserted inserted = next.changes.last as DataInserted;
    expect(inserted.parentPointer, _changes);
    expect(inserted.index, 15);
    expect(inserted.datum.toJson(), _change('counter'));
    expect(
      (next.shown! as Map<String, Object?>)['recent_state_changes'],
      List<Object?>.filled(16, _change('counter')),
    );
    _expectOneChangeBuilt(next.built, 'counter');
  });

  test(
    'a provider that comes and goes is one insertion, one removal',
    () async {
      final w = _wired();
      await w.extension.initialize(ctx);
      w.container.read(_named('counter'));
      final _View view = _View(w.extension)..observe();

      final ProviderSubscription<int> subscription = w.container.listen<int>(
        StateProvider.autoDispose<int>((Ref ref) => 0, name: 'brief'),
        (int? previous, int next) {},
      );
      final DataInserted inserted =
          view.observe().changes.single as DataInserted;
      expect(inserted.parentPointer, _providers);
      expect(inserted.datum.toJson(), 'brief');

      subscription.close();
      await w.container.pump();
      final DataRemoved removed = view.observe().changes.single as DataRemoved;
      expect(removed.parentPointer, _providers);
      expect(removed.datum.toJson(), 'brief');
    },
  );

  test('two changes of one provider are both shown, in order', () async {
    final w = _wired();
    await w.extension.initialize(ctx);
    w.container.read(_named('counter'));
    final _View view = _View(w.extension)..observe();

    w.extension.observer.tracker.record('counter', atTurn: 1);
    w.extension.observer.tracker.record('counter', atTurn: 2);

    expect(view.observe().shown, <String, Object?>{
      'invalidatable_providers': <Object?>['counter'],
      'recent_state_changes': <Object?>[
        _change('counter', atTurn: 1),
        _change('counter', atTurn: 2),
      ],
    });
  });

  test('a mounted view follows initialize and dispose by itself', () async {
    final w = _wired();
    w.container.read(_named('counter'));
    final _View view = _View(w.extension);
    expect(view.observe().shown, isNull);

    await w.extension.initialize(ctx);
    expect(view.observe().shown, <String, Object?>{
      'invalidatable_providers': <Object?>['counter'],
      'recent_state_changes': <Object?>[],
    });

    await w.extension.dispose();
    expect(view.observe().shown, isNull);
  });

  test('a change recorded after a dispose is a datum of its own', () async {
    final w = _wired();
    await w.extension.initialize(ctx);
    final StateProvider<int> counter = _named('counter');
    w.container.read(counter);
    w.container.read(counter.notifier).state++;
    final _View view = _View(w.extension)..observe();

    await w.extension.dispose();
    w.container.read(counter.notifier).state++;
    await w.extension.initialize(ctx);

    final List<DataChange> changes = view.observe().changes;
    expect(
      changes.where((DataChange change) => change.parentPointer == _changes),
      <Matcher>[isA<DataRemoved>(), isA<DataInserted>()],
    );
    expect(changes.whereType<DataValueChanged>(), isEmpty);
  });
}
