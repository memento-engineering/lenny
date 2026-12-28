import 'package:flutter_test/flutter_test.dart';
import 'package:leonard_devtools/src/observation/observation_path.dart';

void main() {
  group('a path', () {
    test('leads back to a member whatever its name is', () {
      for (final String name in <String>[
        'plain',
        'a/b',
        'a~b',
        'a~1b',
        '~0',
        '/',
        '',
        '0',
      ]) {
        final Map<String, Object?> document = <String, Object?>{
          'ns': <String, Object?>{name: 'here', 'other': 'there'},
        };
        final String path = childPath(childPath(kDocumentPath, 'ns'), name);
        expect(valueAt(document, path), (value: 'here'), reason: path);
      }
    });

    test('escapes a tilde before a slash', () {
      expect(childPath('/ns', 'a/b'), '/ns/a~1b');
      expect(childPath('/ns', 'a~1b'), '/ns/a~01b');
      expect(childPath('', ''), '/');
    });

    test('of the document is empty', () {
      const Map<String, Object?> document = <String, Object?>{'a': 1};
      expect(valueAt(document, kDocumentPath)?.value, same(document));
    });

    test('tells a null that is there from nothing', () {
      const Map<String, Object?> document = <String, Object?>{
        'ns': <String, Object?>{'none': null},
      };
      expect(valueAt(document, '/ns/none'), (value: null));
      expect(valueAt(document, '/ns/gone'), isNull);
      expect(valueAt(document, '/ns/none/deeper'), isNull);
    });

    test('takes only a position that is in the list', () {
      const Map<String, Object?> document = <String, Object?>{
        'ns': <Object?>['first', 'second'],
      };
      expect(valueAt(document, '/ns/0'), (value: 'first'));
      expect(valueAt(document, '/ns/1'), (value: 'second'));
      for (final String name in <String>['01', '-1', '+1', '2', '-', 'x', '']) {
        expect(valueAt(document, '/ns/$name'), isNull, reason: name);
      }
    });
  });

  test('children are the members and the items, in order', () {
    expect(
      childrenOf(<String, Object?>{'b': 1, 'a': null}),
      <(String, Object?)>[('b', 1), ('a', null)],
    );
    expect(childrenOf(<Object?>['x', 2]), <(String, Object?)>[
      ('0', 'x'),
      ('1', 2),
    ]);
    for (final Object? leaf in <Object?>[null, 1, 'text', true]) {
      expect(childrenOf(leaf), isEmpty);
      expect(isBranch(leaf), isFalse);
    }
    for (final Object? empty in <Object?>[
      const <String, Object?>{},
      const <Object?>[],
    ]) {
      expect(childrenOf(empty), isEmpty);
      expect(isBranch(empty), isTrue);
    }
  });

  group('an error', () {
    const Map<String, Object?> failure = <String, Object?>{
      'message': 'Bad state: boom',
      'context': 'building Items',
    };
    const ObservationError shown = (
      message: 'Bad state: boom',
      context: 'building Items',
    );

    test('is the member error of a namespace, and the namespace too', () {
      expect(errorAt('/router/error', failure), shown);
      expect(
        errorAt('/router', const <String, Object?>{'error': failure}),
        shown,
      );
    });

    test('is a member error-<n> at any depth beneath a namespace', () {
      expect(errorAt('/router/error-1', failure), shown);
      expect(errorAt('/router/list/0/error-12', failure), shown);
      // The part failed and not the namespace.
      expect(
        errorAt('/router', const <String, Object?>{'error-1': failure}),
        isNull,
      );
    });

    test('is no member error deeper down and no other name', () {
      expect(errorAt('/router/inner/error', failure), isNull);
      for (final String name in <String>[
        'error-',
        'error-x',
        'error-1x',
        'errors',
        'my-error-1',
      ]) {
        expect(errorAt('/router/$name', failure), isNull, reason: name);
      }
    });

    test('is no namespace that is named so', () {
      expect(errorAt('/error', failure), isNull);
      expect(errorAt('/error-1', failure), isNull);
      expect(
        errorAt(kDocumentPath, const <String, Object?>{'error': failure}),
        isNull,
      );
    });

    test('is data in any other shape', () {
      for (final Object? value in <Object?>[
        null,
        'a text',
        const <Object?>['message', 'context'],
        const <String, Object?>{'message': 'alone'},
        const <String, Object?>{'message': 1, 'context': 'building Items'},
      ]) {
        expect(errorAt('/router/error', value), isNull, reason: '$value');
        expect(errorAt('/router/error-1', value), isNull, reason: '$value');
        expect(errorAt('/router', <String, Object?>{'error': value}), isNull);
      }
    });
  });
}
