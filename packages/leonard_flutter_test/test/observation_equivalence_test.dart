library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leonard_flutter_test/leonard_flutter_test.dart';

File _goldenFile(String name) {
  const String relativePath = 'test/goldens';
  for (final String prefix in <String>[
    '../leonard_flutter/',
    'packages/leonard_flutter/',
  ]) {
    final File file = File('$prefix$relativePath/$name.observation.json');
    if (file.existsSync()) return file;
  }
  throw FileSystemException(
    'Cannot locate leonard_flutter golden fixture',
    '$relativePath/$name.observation.json',
  );
}

Map<String, Object?> _loadGolden(String name) {
  return (jsonDecode(_goldenFile(name).readAsStringSync()) as Map)
      .cast<String, Object?>();
}

Map<String, Object?> _documentOf(Map<String, Object?> reply) =>
    (reply['document']! as Map).cast<String, Object?>();

/// [reply] with [members] put in its core.
Map<String, Object?> _withCore(
  Map<String, Object?> reply,
  Map<String, Object?> members,
) {
  final Map<String, Object?> document = _documentOf(reply);
  return <String, Object?>{
    ...reply,
    'document': <String, Object?>{
      ...document,
      'core': <String, Object?>{
        ...(document['core']! as Map).cast<String, Object?>(),
        ...members,
      },
    },
  };
}

void main() {
  group('assertObservationEquivalent', () {
    for (final String name in <String>['core', 'dio', 'riverpod', 'router']) {
      test('$name golden files every fragment in one document', () {
        final Map<String, Object?> golden = _loadGolden(name);
        expect(golden.keys, <String>['document', 'stability']);
        final Map<String, Object?> document = _documentOf(golden);
        expect(document.keys, <String>['core', if (name != 'core') name]);
        expect((document['core']! as Map).keys, <String>[
          'semantics',
          'errors',
        ]);
        assertObservationEquivalent(golden, golden);
      });
    }

    test('two replies without a document are not equivalent', () {
      Map<String, Object?> flat() => <String, Object?>{
        'semantics': <Object?>[],
        'errors': <Object?>[],
        'stability': <String, Object?>{'policy': 'action_relative'},
        'extensions': <String, Object?>{},
      };
      expect(
        () => assertObservationEquivalent(flat(), flat()),
        throwsA(isA<TestFailure>()),
      );
      // One such reply is enough, on either side.
      final Map<String, Object?> golden = _loadGolden('core');
      expect(
        () => assertObservationEquivalent(golden, flat()),
        throwsA(isA<TestFailure>()),
      );
      expect(
        () => assertObservationEquivalent(flat(), golden),
        throwsA(isA<TestFailure>()),
      );
    });

    test('a document without a core is not equivalent', () {
      const Map<String, Object?> reply = <String, Object?>{
        'document': <String, Object?>{},
      };
      expect(
        () => assertObservationEquivalent(reply, reply),
        throwsA(isA<TestFailure>()),
      );
    });

    test('detects different stability', () {
      final Map<String, Object?> golden = _loadGolden('core');
      expect(
        () => assertObservationEquivalent(golden, <String, Object?>{
          ...golden,
          'stability': <String, Object?>{'policy': 'quiet_frame'},
        }),
        throwsA(isA<TestFailure>()),
      );
    });

    test('detects different semantics list', () {
      final Map<String, Object?> base = _loadGolden('core');
      final Map<String, Object?> diverged = _withCore(base, <String, Object?>{
        'semantics': <Map<String, Object?>>[
          <String, Object?>{
            'id': 1,
            'role': 'button',
            'label': 'Sign in',
            'rect': <int>[0, 0, 120, 48],
          },
        ],
      });
      expect(
        () => assertObservationEquivalent(base, diverged),
        throwsA(isA<TestFailure>()),
      );
    });

    test('a routes member is not compared', () {
      final Map<String, Object?> golden = _loadGolden('core');
      final Map<String, Object?> legacy = _withCore(golden, <String, Object?>{
        'routes': <String>['login'],
      });
      final Map<String, Object?> perception = _withCore(
        golden,
        <String, Object?>{
          'routes': <String>['home'],
        },
      );
      expect(
        () => assertObservationEquivalent(legacy, perception),
        returnsNormally,
      );
    });

    test('detects divergent extension fragment', () {
      final Map<String, Object?> base = _loadGolden('dio');
      final Map<String, Object?> diverged = <String, Object?>{
        ...base,
        'document': <String, Object?>{
          ..._documentOf(base),
          'dio': <String, Object?>{
            'in_flight': <Object?>[],
            'recent_completed': <Object?>[],
          },
        },
      };
      expect(
        () => assertObservationEquivalent(base, diverged),
        throwsA(isA<TestFailure>()),
      );
    });
  });
}
