import 'dart:convert';

import 'package:leonard_agent/leonard_agent.dart';
import 'package:test/test.dart';

/// The JSON Patch [json] writes, as a reply brings it.
List<Object?> _patch(String json) => jsonDecode(json) as List<Object?>;

Object? _apply(String document, String patch) =>
    applyJsonPatch(jsonDecode(document), _patch(patch));

void _expectThrows(String document, Object? operation) => expect(
  () => applyJsonPatch(jsonDecode(document), <Object?>[operation]),
  throwsA(isA<JsonPatchError>()),
  reason: 'operation: $operation',
);

void main() {
  group('applyJsonPatch', () {
    test('applies add, remove, replace and move to maps and lists', () {
      for (final (String document, String patch, String result)
          in <(String, String, String)>[
            // Members.
            (
              '{"a": 1}',
              '[{"op": "add", "path": "/b", "value": {"c": 2}}]',
              '{"a": 1, "b": {"c": 2}}',
            ),
            (
              '{"a": 1}',
              '[{"op": "add", "path": "/a", "value": 2}]',
              '{"a": 2}',
            ),
            (
              '{"a": 1}',
              '[{"op": "add", "path": "/b", "value": null}]',
              '{"a": 1, "b": null}',
            ),
            (
              '{"a": 1, "b": 2}',
              '[{"op": "remove", "path": "/a"}]',
              '{"b": 2}',
            ),
            (
              '{"a": {"b": null}}',
              '[{"op": "replace", "path": "/a/b", "value": [3]}]',
              '{"a": {"b": [3]}}',
            ),
            (
              '{"a": {"b": 1}, "c": {}}',
              '[{"op": "move", "from": "/a/b", "path": "/c/d"}]',
              '{"a": {}, "c": {"d": 1}}',
            ),
            // Elements.
            (
              '{"l": [1, 2]}',
              '[{"op": "add", "path": "/l/1", "value": 9}]',
              '{"l": [1, 9, 2]}',
            ),
            (
              '{"l": [1, 2]}',
              '[{"op": "add", "path": "/l/2", "value": 9}]',
              '{"l": [1, 2, 9]}',
            ),
            (
              '{"l": [1, 2, 3]}',
              '[{"op": "remove", "path": "/l/1"}]',
              '{"l": [1, 3]}',
            ),
            (
              '{"l": [{"a": 1}, 2]}',
              '[{"op": "replace", "path": "/l/0/a", "value": 5},'
                  ' {"op": "replace", "path": "/l/1", "value": null}]',
              '{"l": [{"a": 5}, null]}',
            ),
            (
              '{"l": [1, 2], "m": [3]}',
              '[{"op": "move", "from": "/l/0", "path": "/m/0"}]',
              '{"l": [2], "m": [1, 3]}',
            ),
            // The path is read after the removal, both ways.
            (
              '[1, 2, 3]',
              '[{"op": "move", "from": "/0", "path": "/2"}]',
              '[2, 3, 1]',
            ),
            (
              '[1, 2, 3]',
              '[{"op": "move", "from": "/2", "path": "/0"}]',
              '[3, 1, 2]',
            ),
            // A path that only begins with the text of `from` is another one.
            (
              '{"a": 1}',
              '[{"op": "move", "from": "/a", "path": "/ab"}]',
              '{"ab": 1}',
            ),
            // The whole document.
            ('{"a": 1}', '[{"op": "add", "path": "", "value": [1]}]', '[1]'),
            (
              '{"a": 1}',
              '[{"op": "replace", "path": "", "value": null}]',
              'null',
            ),
            ('{"a": [1, {"b": null}]}', '[]', '{"a": [1, {"b": null}]}'),
            // A member the operation does not use.
            (
              '{"a": 1}',
              '[{"op": "remove", "path": "/a", "from": 3, "x": 1}]',
              '{}',
            ),
          ]) {
        expect(
          _apply(document, patch),
          jsonDecode(result),
          reason: '$patch on $document',
        );
      }

      // Equal maps can differ in order, so the order is compared by itself.
      final Object? replaced = _apply(
        '{"a": 1, "b": 2, "c": 3}',
        '[{"op": "replace", "path": "/a", "value": 9}]',
      );
      expect((replaced! as Map<String, Object?>).keys.toList(), <String>[
        'a',
        'b',
        'c',
      ]);
    });

    test('reads ~0, ~1 and - in a path', () {
      const String document = '{"a/b": 1, "m~n": 2, "~1": 3, "/": 4}';
      expect(_apply(document, '[{"op": "remove", "path": "/a~1b"}]'), {
        'm~n': 2,
        '~1': 3,
        '/': 4,
      });
      expect(
        _apply(document, '[{"op": "replace", "path": "/m~0n", "value": 9}]'),
        {'a/b': 1, 'm~n': 9, '~1': 3, '/': 4},
      );
      // `~01` is the name `~1` and not a slash.
      expect(
        _apply(document, '[{"op": "move", "from": "/~01", "path": "/x"}]'),
        {'a/b': 1, 'm~n': 2, 'x': 3, '/': 4},
      );

      expect(
        _apply('{"l": [1]}', '[{"op": "add", "path": "/l/-", "value": 2}]'),
        {
          'l': [1, 2],
        },
      );
      expect(
        _apply('[1, 2, 3]', '[{"op": "move", "from": "/0", "path": "/-"}]'),
        [2, 3, 1],
      );
      expect(
        _apply(
          '{"-": 1}',
          '[{"op": "replace", "path": "/-", "value": {"-": 2}},'
              ' {"op": "remove", "path": "/-/-"}]',
        ),
        {'-': <String, Object?>{}},
      );
    });

    test('leaves the document and the patch it was given unchanged', () {
      const String documentJson = '{"a": {"l": [1, {"b": 2}]}, "c": 3}';
      const String patchJson =
          '[{"op": "add", "path": "/n", "value": {"l": [{"x": 1}]}},'
          ' {"op": "add", "path": "/n/l/0/y", "value": 2},'
          ' {"op": "replace", "path": "/c", "value": {"z": []}},'
          ' {"op": "add", "path": "/c/z/-", "value": 4},'
          ' {"op": "remove", "path": "/a/l/0"}]';
      final Object? document = jsonDecode(documentJson);
      final List<Object?> patch = _patch(patchJson);

      final Object? result = applyJsonPatch(document, patch);

      const Map<String, Object?> expected = <String, Object?>{
        'a': {
          'l': [
            {'b': 2},
          ],
        },
        'c': {
          'z': [4],
        },
        'n': {
          'l': [
            {'x': 1, 'y': 2},
          ],
        },
      };
      expect(result, expected);
      expect(document, jsonDecode(documentJson));
      expect(patch, jsonDecode(patchJson));

      // Nothing of the result is shared, whether it was in the document or
      // came with the patch.
      final Map<String, dynamic> changed = result! as Map<String, dynamic>;
      (changed['a'] as Map<String, dynamic>)['l'][0]['b'] = 'changed';
      (changed['n'] as Map<String, dynamic>)['l'][0]['x'] = 'changed';
      (changed['c'] as Map<String, dynamic>)['z'].add('changed');
      expect(document, jsonDecode(documentJson));
      expect(patch, jsonDecode(patchJson));

      final List<Object?> failing = <Object?>[
        ...patch,
        <String, Object?>{'op': 'remove', 'path': '/absent'},
      ];
      expect(
        () => applyJsonPatch(document, failing),
        throwsA(isA<JsonPatchError>()),
      );
      expect(document, jsonDecode(documentJson));
      expect(failing.take(patch.length), jsonDecode(patchJson));
    });

    test('throws for an operation it does not know', () {
      // Each would be right by RFC 6902 or has all members of an `add`.
      _expectThrows('{"a": 1}', {'op': 'copy', 'from': '/a', 'path': '/b'});
      _expectThrows('{"a": 1}', {'op': 'test', 'path': '/a', 'value': 1});
      _expectThrows('{"a": 1}', {'op': 'frobnicate', 'path': '/a', 'value': 1});
    });

    test('throws for a path that leads nowhere', () {
      const String document =
          '{"a": 1, "l": [1, [2]], "s": "text", "n": null, "m": {"x": {}},'
          ' "~": 0, "~2": 0, "": {"b": 1}}';
      final List<Map<String, Object?>> operations = <Map<String, Object?>>[
        // Absent members, and an absent parent.
        {'op': 'remove', 'path': '/absent'},
        {'op': 'replace', 'path': '/absent', 'value': 1},
        {'op': 'move', 'from': '/absent', 'path': '/b'},
        {'op': 'add', 'path': '/absent/b', 'value': 1},
        // Past the end.
        {'op': 'add', 'path': '/l/3', 'value': 1},
        {'op': 'remove', 'path': '/l/2'},
        {'op': 'replace', 'path': '/l/2', 'value': 1},
        {'op': 'move', 'from': '/l/2', 'path': '/b'},
        // One is left after the removal, so 2 is past the end.
        {'op': 'move', 'from': '/l/0', 'path': '/l/2'},
        {'op': 'add', 'path': '/l/99999999999999999999999', 'value': 1},
        // The end of a list, where only an `add` can go.
        {'op': 'remove', 'path': '/l/-'},
        {'op': 'replace', 'path': '/l/-', 'value': 1},
        {'op': 'move', 'from': '/l/-', 'path': '/b'},
        {'op': 'add', 'path': '/l/-/0', 'value': 1},
        // No indexes.
        for (final String token in <String>['01', '+1', '-1', 'x', '', ' 1'])
          for (final String op in <String>['add', 'remove', 'replace'])
            {'op': op, 'path': '/l/$token', 'value': 1},
        {'op': 'add', 'path': '/l/01/0', 'value': 1},
        // Through a value that holds nothing.
        for (final String name in <String>['s', 'n', 'a'])
          for (final String op in <String>['add', 'remove', 'replace'])
            {'op': op, 'path': '/$name/0', 'value': 1},
        {'op': 'add', 'path': '/s/0/0', 'value': 1},
        // No path at all.
        {'op': 'add', 'path': 'a', 'value': 1},
        {'op': 'remove', 'path': 'a'},
        {'op': 'move', 'from': 'a', 'path': '/b'},
        {'op': 'add', 'path': '/b~2', 'value': 1},
        {'op': 'add', 'path': '/b~', 'value': 1},
        {'op': 'remove', 'path': '/~2'},
        {'op': 'remove', 'path': '/~'},
        // Into the value it moves. In the list the next element would take the
        // place of the moved one and hold the path.
        {'op': 'move', 'from': '/m', 'path': '/m/x/y'},
        {'op': 'move', 'from': '/l/0', 'path': '/l/0/0'},
        {'op': 'move', 'from': '', 'path': '/b'},
        {'op': 'remove', 'path': ''},
      ];
      for (final Map<String, Object?> operation in operations) {
        _expectThrows(document, operation);
      }
    });

    test('throws for an operation that is not a map of the right members', () {
      for (final Object? operation in <Object?>[
        'remove',
        null,
        <Object?>['remove', '/a'],
        <String, Object?>{'path': '/a', 'value': 1},
        <String, Object?>{'op': 1, 'path': '/a', 'value': 1},
        <String, Object?>{'op': 'remove'},
        <String, Object?>{'op': 'remove', 'path': 0},
        <String, Object?>{'op': 'add', 'path': '/b'},
        <String, Object?>{'op': 'replace', 'path': '/a'},
        <String, Object?>{'op': 'move', 'path': '/b'},
        <String, Object?>{'op': 'move', 'from': 0, 'path': '/b'},
      ]) {
        _expectThrows('{"a": 1}', operation);
      }
      expect('${JsonPatchError('why')}', 'JsonPatchError: why');
    });
  });
}
