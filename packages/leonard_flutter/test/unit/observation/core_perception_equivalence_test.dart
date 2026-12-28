library;

import 'dart:convert';
import 'dart:io';

import 'package:leonard_flutter/contract.dart';
import 'package:leonard_flutter/src/observation/core_perception.dart';
import 'package:leonard_flutter/src/errors/error_ring_buffer.dart';
import 'package:leonard_flutter/src/semantics/semantics_capture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genesis_tree/genesis_tree.dart' as genesis;

/// Dual-prefix golden resolver (mirrors
/// test/harness/observation_equivalence_test.dart) so the test passes whether
/// run from the package dir or the workspace root.
File _goldenFile(String name) {
  const String relativePath = 'test/goldens';
  for (final String prefix in <String>['', 'packages/leonard_flutter/']) {
    final File f = File('$prefix$relativePath/$name.observation.json');
    if (f.existsSync()) return f;
  }
  throw FileSystemException(
    'Cannot locate golden fixture — run from package or workspace root',
    '$relativePath/$name.observation.json',
  );
}

Map<String, Object?> _loadGolden(String name) =>
    (jsonDecode(_goldenFile(name).readAsStringSync()) as Map)
        .cast<String, Object?>();

/// The entry that [json], an error of a golden, was written from.
ErrorEntry _entryOf(Map<String, Object?> json) => ErrorEntry(
  seq: json['seq']! as int,
  message: json['message']! as String,
  frames: (json['frames']! as List<Object?>).cast<String>(),
  wallClockOffsetMs: json['wallClockOffsetMs']! as int,
);

/// Reads what [CorePerception] shows for the given values, from a tree of its
/// own.
Map<String, Object?> _coreFragment({
  required SemanticsSnapshot snapshot,
  required List<ErrorEntry> errors,
}) {
  final CoreSemantics semantics = CoreSemantics();
  final ObservationTree tree = ObservationTree(
    sources: <String, genesis.Component Function()>{
      'core': () => CorePerception(semantics, () => errors),
    },
    log: printOnFailure,
  );
  addTearDown(tree.dispose);
  semantics.show(snapshot);
  return tree.read()['core']!;
}

void main() {
  test('golden anchor: the core shows the semantics and the errors of '
      'core.observation.json', () {
    final Map<String, Object?> golden =
        (_loadGolden('core')['document']! as Map<String, Object?>)['core']!
            as Map<String, Object?>;

    final Map<String, Object?> core = _coreFragment(
      snapshot: SemanticsSnapshot.forTesting(
        nodes: (golden['semantics']! as List<Object?>)
            .map((Object? e) => (e! as Map).cast<String, Object>())
            .toList(growable: false),
      ),
      errors: (golden['errors']! as List<Object?>)
          .map((Object? e) => _entryOf((e! as Map).cast<String, Object?>()))
          .toList(growable: false),
    );

    // The golden is from before the route layers, so its core has none.
    const List<String> shared = <String>['semantics', 'errors'];
    expect(golden.keys, shared);
    expect(core.keys.where(shared.contains), shared);
    for (final String key in shared) {
      expect(
        jsonEncode(core[key]),
        jsonEncode(golden[key]),
        reason: 'core "$key" must match the golden',
      );
    }
  });

  test('the core shows semantics, route_layers and errors, in that order', () {
    const List<Map<String, Object>> nodes = <Map<String, Object>>[
      <String, Object>{'id': 1, 'role': 'button', 'label': 'Sign in'},
    ];
    const List<Map<String, Object?>> layers = <Map<String, Object?>>[
      <String, Object?>{'node': 1, 'name': null},
      <String, Object?>{'node': 2, 'name': 'Alert'},
    ];
    final List<ErrorEntry> errors = <ErrorEntry>[
      ErrorEntry(
        seq: 1,
        message: 'boom',
        frames: const <String>['#0 main'],
        wallClockOffsetMs: 42,
      ),
    ];

    final Map<String, Object?> core = _coreFragment(
      snapshot: const SemanticsSnapshot.forTesting(
        nodes: nodes,
        routeLayers: layers,
      ),
      errors: errors,
    );

    // As text, so the order of the members counts, at every depth.
    expect(
      jsonEncode(core),
      jsonEncode(<String, Object?>{
        'semantics': nodes,
        'route_layers': layers,
        'errors': <Object?>[for (final ErrorEntry e in errors) e.toJson()],
      }),
    );
  });

  test('an app that shows nothing gives three empty lists', () {
    expect(
      _coreFragment(
        snapshot: SemanticsSnapshot.empty,
        errors: const <ErrorEntry>[],
      ),
      <String, Object?>{
        'semantics': <Object?>[],
        'route_layers': <Object?>[],
        'errors': <Object?>[],
      },
    );
  });

  test('each read shows the errors of its moment', () {
    final List<ErrorEntry> errors = <ErrorEntry>[];
    final ObservationTree tree = ObservationTree(
      sources: <String, genesis.Component Function()>{
        'core': () => CorePerception(CoreSemantics(), () => errors),
      },
      log: printOnFailure,
    );
    addTearDown(tree.dispose);
    expect(tree.read()['core']!['errors'], isEmpty);

    final ErrorEntry entry = ErrorEntry(
      seq: 1,
      message: 'boom',
      frames: const <String>['#0 main'],
      wallClockOffsetMs: 42,
    );
    errors.add(entry);

    expect(tree.read()['core']!['errors'], <Object?>[entry.toJson()]);
  });
}
