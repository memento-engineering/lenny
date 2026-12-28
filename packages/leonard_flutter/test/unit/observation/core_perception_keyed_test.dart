/// Pins which records of the core perception one observation builds again, and
/// what a reader is told changed.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart' as genesis;
import 'package:leonard_flutter/contract.dart';
import 'package:leonard_flutter/src/errors/error_ring_buffer.dart';
import 'package:leonard_flutter/src/observation/core_perception.dart';
import 'package:leonard_flutter/src/semantics/semantics_capture.dart';

typedef _Record = Map<String, Object>;

/// The element of each record or entry, with the component it held when this
/// was noted, by the record's identity.
typedef _Held =
    Map<Object?, ({genesis.Element element, genesis.Component component})>;

/// Mounts the core perception as a host does: under a document, and under a
/// clock that ticks at each observation. Only [observe] runs a frame.
final class _View {
  /// Shows the entries of [errors], or none.
  _View({ErrorRingBuffer? errors}) {
    binding = genesis.TreeBinding()..framesEnabled = false;
    binding.attachRoot(
      genesis.StateNotifierProvider<ObservationClock, ObservationTime>.value(
        value: clock,
        child: Document(
          painter: painter,
          child: CorePerception(
            semantics,
            () => errors?.entries ?? const <ErrorEntry>[],
          ),
        ),
      ),
    );
    addTearDown(() {
      binding.dispose();
      clock.dispose();
      semantics.dispose();
    });
  }

  final ChangePainter painter = ChangePainter();
  final ObservationClock clock = ObservationClock(DateTime.now);
  final CoreSemantics semantics = CoreSemantics();
  late final genesis.TreeBinding binding;

  /// Makes one observation of [records] and gives what it changed in the
  /// document. Expects that the document then shows exactly [records].
  List<DataChange> observe([List<_Record> records = const <_Record>[]]) {
    semantics.show(SemanticsSnapshot.forTesting(nodes: records));
    clock.tick();
    binding.pump();
    // As text, so the order of the members counts, at every depth.
    expect(jsonEncode(_shown('semantics')), jsonEncode(records));
    return painter.take().entries;
  }

  Object? _shown(String name) =>
      (painter.current!.toJson()! as Map<String, Object?>)[name];

  /// What each record holds now, by the value of its field [identity].
  _Held held(String identity) {
    final _Held found = _Held.identity();
    void visit(genesis.Element element, genesis.Element? nearest) {
      final genesis.Component component = element.component;
      if (component is Field && component.name == identity) {
        found[component.value] = (
          element: nearest!,
          component: nearest.component,
        );
      }
      final genesis.Element? node = component is Node ? element : nearest;
      element.visitChildren((genesis.Element child) => visit(child, node));
    }

    visit(binding.rootElement!, null);
    return found;
  }
}

/// Expects that every one of [before] is still there in the same element, and
/// that all hold the same component but those of [rebuilt], which hold another.
void _expectKept(
  _Held before,
  _Held after, {
  Set<Object> rebuilt = const <Object>{},
}) {
  expect(before, isNotEmpty);
  before.forEach((Object? id, held) {
    final now = after[id];
    expect(now, isNotNull, reason: '$id is gone');
    expect(
      identical(now!.element, held.element),
      isTrue,
      reason: 'the element of $id',
    );
    expect(
      identical(now.component, held.component),
      !rebuilt.contains(id),
      reason: 'the component of $id',
    );
  });
}

/// A record with new maps and lists at each call.
_Record _record(int id, {String? label}) => <String, Object>{
  'id': id,
  'role': 'button',
  'rect': <int>[0, id * 10, 100, id * 10 + 10],
  'label': label ?? 'record $id',
  'actions': <String>['tap'],
};

/// A record with all the members the capture can write, in its order, and new
/// maps and lists at each call. A null [label] is left out.
_Record _fullRecord(
  int id, {
  String? label = 'Volume',
  int bottom = 48,
  int pos = 10,
}) => <String, Object>{
  'id': id,
  'role': 'slider',
  'rect': <int>[0, 0, 320, bottom],
  'label': ?label,
  'identifier': 'volume-$id',
  'value': '40%',
  'hint': 'Drag to change',
  'state': <String>['selected', 'focused'],
  'actions': <String>['increase', 'decrease'],
  'scroll': <String, Object>{'pos': pos, 'max': 100},
};

void main() {
  test('one new label among 100 records is one change', () {
    List<_Record> records({String? label}) => <_Record>[
      for (int id = 1; id <= 100; id++)
        _record(id, label: id == 43 ? label : null),
    ];
    final _View view = _View()..observe(records());
    final _Held before = view.held('id');
    expect(before, hasLength(100));

    final List<DataChange> changes = view.observe(records(label: 'new'));

    _expectKept(before, view.held('id'), rebuilt: <Object>{43});
    final DataValueChanged changed = changes.single as DataValueChanged;
    expect(changed.parentPointer, '/core/semantics/42');
    expect(changed.previousValue, 'record 43');
    expect(changed.value, 'new');
  });

  test('new maps of equal content change nothing', () {
    List<_Record> records() => <_Record>[
      for (int id = 1; id <= 3; id++) _fullRecord(id),
    ];
    final _View view = _View()..observe(records());
    final _Held before = view.held('id');
    expect(before, hasLength(3));

    final List<DataChange> changes = view.observe(records());

    _expectKept(before, view.held('id'));
    expect(changes, isEmpty);
  });

  test('a record that joins at the front is one insertion', () {
    final _View view = _View()
      ..observe(<_Record>[for (int id = 1; id <= 5; id++) _record(id)]);
    final _Held before = view.held('id');
    expect(before, hasLength(5));

    final List<DataChange> changes = view.observe(<_Record>[
      _record(6),
      for (int id = 1; id <= 5; id++) _record(id),
    ]);

    _expectKept(before, view.held('id'));
    final DataInserted inserted = changes.single as DataInserted;
    expect(inserted.parentPointer, '/core/semantics');
    expect(inserted.index, 0);
    expect(jsonEncode(inserted.datum.toJson()), jsonEncode(_record(6)));
  });

  test('a record that leaves is one removal', () {
    final _View view = _View()
      ..observe(<_Record>[for (int id = 1; id <= 5; id++) _record(id)]);
    final _Held before = view.held('id');

    final List<DataChange> changes = view.observe(<_Record>[
      for (int id = 1; id <= 5; id++)
        if (id != 3) _record(id),
    ]);

    _expectKept(before..remove(3), view.held('id'));
    final DataRemoved removed = changes.single as DataRemoved;
    expect(removed.parentPointer, '/core/semantics');
    expect(removed.index, 2);
    expect(jsonEncode(removed.datum.toJson()), jsonEncode(_record(3)));
  });

  test('new content in a list or a map builds only its record again', () {
    List<_Record> records({int bottom = 48, int pos = 10}) => <_Record>[
      _fullRecord(1),
      _fullRecord(2, bottom: bottom, pos: pos),
      _fullRecord(3),
    ];
    final _View view = _View()..observe(records());

    // Each observation also checks that the new content is shown.
    final _Held first = view.held('id');
    view.observe(records(bottom: 60));
    final _Held second = view.held('id');
    _expectKept(first, second, rebuilt: <Object>{2});

    view.observe(records(bottom: 60, pos: 25));
    _expectKept(second, view.held('id'), rebuilt: <Object>{2});
  });

  test('a record shows exactly the members it has, in their order', () {
    List<_Record> records({required String? label}) => <_Record>[
      _fullRecord(1),
      _fullRecord(2, label: label),
      _fullRecord(3),
    ];
    final _View view = _View()..observe(records(label: 'Volume'));

    // Each observation also checks the members and their order.
    final _Held first = view.held('id');
    view.observe(records(label: null));
    final _Held second = view.held('id');
    _expectKept(first, second, rebuilt: <Object>{2});

    view.observe(records(label: 'Volume'));
    _expectKept(second, view.held('id'), rebuilt: <Object>{2});
  });

  test('a new error is one insertion', () {
    final ErrorRingBuffer ring = ErrorRingBuffer(
      capacity: 10,
      sessionClock: Stopwatch(),
    );
    ring.add('first', StackTrace.current);
    ring.add('second', StackTrace.current);
    final _View view = _View(errors: ring)..observe();
    final _Held before = view.held('seq');
    expect(before.keys, <Object>[1, 2]);

    final ErrorEntry added = ring.add('third', StackTrace.current);
    final List<DataChange> changes = view.observe();

    _expectKept(before, view.held('seq'));
    final DataInserted inserted = changes.single as DataInserted;
    expect(inserted.parentPointer, '/core/errors');
    expect(inserted.index, 2);
    expect(jsonEncode(inserted.datum.toJson()), jsonEncode(added.toJson()));
  });

  test('an error in a full ring also removes the oldest', () {
    final ErrorRingBuffer ring = ErrorRingBuffer(
      capacity: 2,
      sessionClock: Stopwatch(),
    );
    final ErrorEntry oldest = ring.add('first', StackTrace.current);
    ring.add('second', StackTrace.current);
    final _View view = _View(errors: ring)..observe();
    final _Held before = view.held('seq');

    final ErrorEntry added = ring.add('third', StackTrace.current);
    final List<DataChange> changes = view.observe();

    final _Held after = view.held('seq');
    expect(after.keys, <Object>[2, 3]);
    _expectKept(before..remove(1), after);
    expect(changes, hasLength(2));
    final DataRemoved removed = changes.first as DataRemoved;
    expect(removed.parentPointer, '/core/errors');
    expect(removed.index, 0);
    expect(jsonEncode(removed.datum.toJson()), jsonEncode(oldest.toJson()));
    final DataInserted inserted = changes.last as DataInserted;
    expect(inserted.parentPointer, '/core/errors');
    expect(inserted.index, 1);
    expect(jsonEncode(inserted.datum.toJson()), jsonEncode(added.toJson()));
  });
}
