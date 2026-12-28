import 'dart:convert';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:leonard_contract/leonard_contract.dart';
import 'package:leonard_native/leonard_native.dart';
import 'package:test/test.dart';

final class _Snapshots extends StateNotifier<NativeSnapshot?> {
  _Snapshots(super.state);

  void show(NativeSnapshot snapshot) => state = snapshot;
}

/// What each component of native's made in its last build, by its element: the
/// component of its child, and the id of the list element it belongs to.
typedef _Builds = Map<Element, ({int? id, Component? child})>;

/// Mounts `const NativePerception()` as a host does, over a notifier of its
/// own, and beneath an observation clock.
final class _View {
  _View(NativeSnapshot? first) : snapshots = _Snapshots(first) {
    binding.attachRoot(
      StateNotifierProvider<ObservationClock, ObservationTime>.value(
        value: clock,
        child: Document(
          painter: painter,
          child:
              StateNotifierProvider<
                StateNotifier<NativeSnapshot?>,
                NativeSnapshot?
              >.value(value: snapshots, child: const NativePerception()),
        ),
      ),
    );
    addTearDown(() {
      binding.dispose();
      clock.dispose();
      snapshots.dispose();
    });
    observe();
    painter.take();
  }

  final _Snapshots snapshots;
  final ObservationClock clock = ObservationClock(DateTime.now);
  final ChangePainter painter = ChangePainter();
  final TreeBinding binding = TreeBinding();

  /// Makes one observation, as an `ObservationTree` does.
  void observe() {
    clock.tick();
    binding.pump();
  }

  /// Runs [act] and one observation, and gives the ids of the list elements of
  /// which a component was built. Null stands for the perception and its list.
  ///
  /// A build makes a new child component, so a component whose child is still
  /// the identical one was not built.
  Set<int?> builtBy([void Function()? act]) {
    final _Builds before = _builds();
    act?.call();
    observe();
    return <int?>{
      for (final MapEntry<Element, ({int? id, Component? child})> entry
          in _builds().entries)
        if (!before.containsKey(entry.key) ||
            !identical(before[entry.key]!.child, entry.value.child))
          entry.value.id,
    };
  }

  _Builds _builds() {
    final _Builds builds =
        Map<Element, ({int? id, Component? child})>.identity();
    void collect(Element element, int? above) {
      final int? id = switch (element.component.key) {
        ValueKey<Object?>(value: final int id) => id,
        _ => above,
      };
      if (element is BuildableElement) {
        builds[element] = (id: id, child: element.child?.component);
      }
      element.visitChildren((Element child) => collect(child, id));
    }

    void find(Element element) {
      if (element.component is NativePerception) {
        collect(element, null);
      } else {
        element.visitChildren(find);
      }
    }

    find(binding.rootElement!);
    return builds;
  }
}

/// A snapshot of 100 nodes, all of them new objects. [labels] replaces the
/// label of the nodes with these ids.
NativeSnapshot _hundred({Map<int, String> labels = const <int, String>{}}) =>
    NativeSnapshot(
      platform: 'ios',
      nodes: <NativeNode>[
        for (int id = 1; id <= 100; id++)
          NativeNode(
            id: id,
            role: 'button',
            label: labels[id] ?? 'Button $id',
            rect: <int>[0, id, 10, id + 1],
            actions: <String>['tap'],
          ),
      ],
    );

void main() {
  test('an observation without a new snapshot builds nothing', () {
    final _View view = _View(_hundred());

    expect(view.builtBy(), isEmpty);
    expect(view.painter.take().entries, isEmpty);
  });

  test('a new label builds that element alone and is one change', () {
    final _View view = _View(_hundred());

    final Set<int?> built = view.builtBy(
      () => view.snapshots.show(_hundred(labels: <int, String>{42: 'Changed'})),
    );

    expect(built, <int?>{null, 42});
    expect(
      view.painter.take().entries.single,
      isA<DataValueChanged>()
          .having((DataValueChanged c) => c.previousValue, 'old', 'Button 42')
          .having((DataValueChanged c) => c.value, 'new', 'Changed')
          .having(
            (DataValueChanged c) => c.parentPointer,
            'parentPointer',
            '/native/elements/41',
          ),
    );
  });

  test('an equal snapshot builds no element and is no change', () {
    final _View view = _View(_hundred());

    expect(view.builtBy(() => view.snapshots.show(_hundred())), <int?>{null});
    expect(view.painter.take().entries, isEmpty);
  });

  test('the fragment holds what toRecord writes in its order', () {
    final NativeSnapshot snapshot = NativeSnapshot(
      platform: 'android',
      nodes: <NativeNode>[
        NativeNode(
          id: 1,
          role: 'textfield',
          label: 'Email',
          value: 'a@b.c',
          rect: <int>[1, 2, 3, 4],
          state: <String>['focused'],
          actions: <String>['tap', 'longPress'],
          scroll: <String, Object?>{
            'position': 10,
            'range': <String, Object?>{
              'min': 0,
              'stops': <int>[10, 20],
            },
          },
          a11yId: 'email',
          xpath: '//android.widget.EditText[1]',
          resourceId: 'com.example:id/email',
          platformType: 'android.widget.EditText',
          depth: 4,
          parentId: 2,
        ),
        NativeNode(id: 2, role: 'text', rect: <int>[5, 6, 7, 8]),
      ],
    );
    final _View view = _View(snapshot);

    final Map<String, Object?> expected = <String, Object?>{
      'platform': 'android',
      'node_count': 2,
      'elements': <Map<String, Object?>>[
        for (final NativeNode node in snapshot.nodes) node.toRecord(),
      ],
    };
    expect(jsonEncode(view.painter.current), jsonEncode(expected));
  });

  test('a member that appears is one insertion', () {
    NativeSnapshot labelled(String? label) => NativeSnapshot(
      platform: 'ios',
      nodes: <NativeNode>[
        NativeNode(
          id: 1,
          role: 'button',
          label: label,
          rect: <int>[1, 2, 3, 4],
          actions: <String>['tap'],
          a11yId: 'send',
        ),
      ],
    );
    final _View view = _View(labelled(null));

    view.snapshots.show(labelled('Send'));
    view.observe();

    expect(
      view.painter.take().entries.single,
      isA<DataInserted>()
          .having((DataInserted c) => c.datum.name, 'name', 'label')
          .having((DataInserted c) => c.datum.toJson(), 'value', 'Send')
          .having((DataInserted c) => c.index, 'index', 3),
    );
  });

  test('no snapshot shows nothing', () {
    final _View view = _View(null);
    expect(view.painter.current, isNull);

    view.snapshots.show(_hundred());
    view.observe();

    expect(view.painter.current, isNotNull);
  });

  test('no provider above it shows nothing', () {
    final ChangePainter painter = ChangePainter();
    final TreeBinding binding = TreeBinding();
    addTearDown(binding.dispose);
    binding.attachRoot(
      Document(painter: painter, child: const NativePerception()),
    );
    binding.pump();

    expect(painter.current, isNull);
  });
}
