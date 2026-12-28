import 'dart:convert';

/// Applies [patch], a JSON Patch (RFC 6902), to a copy of the decoded JSON
/// [document] and returns that copy.
///
/// It knows the operations `add`, `remove`, `replace` and `move`. It throws a
/// [StateError] for any other, and for a `remove`, a `replace` or a `from` that
/// names nothing, so that a wrong patch cannot pass.
Object? applyJsonPatch(Object? document, List<Map<String, Object?>> patch) {
  // One member around the document, so that every pointer has a parent.
  final Map<String, Object?> holder = <String, Object?>{'': _copy(document)};
  for (final Map<String, Object?> operation in patch) {
    final Object path = operation['path']!;
    switch (operation['op']) {
      case 'add':
        // A copy as well: a later operation may change what this one brings.
        _add(holder, path, _copy(operation['value']));
      case 'remove':
        _remove(holder, path);
      case 'replace':
        _remove(holder, path);
        _add(holder, path, _copy(operation['value']));
      case 'move':
        _add(holder, path, _remove(holder, operation['from']!));
      case final Object? other:
        throw StateError('unknown operation $other');
    }
  }
  return holder[''];
}

Object? _copy(Object? json) => jsonDecode(jsonEncode(json));

/// The value that holds what [pointer] names, and its name or index in there.
(Object?, String) _find(Map<String, Object?> holder, Object pointer) {
  final List<String> tokens = <String>[
    for (final String token in '$pointer'.split('/'))
      token.replaceAll('~1', '/').replaceAll('~0', '~'),
  ];
  Object? parent = holder;
  for (final String token in tokens.take(tokens.length - 1)) {
    parent = switch (parent) {
      final Map<String, Object?> map when map.containsKey(token) => map[token],
      final List<Object?> list => list[_index(token, list.length)],
      _ => throw StateError('$pointer names nothing'),
    };
  }
  return (parent, tokens.last);
}

void _add(Map<String, Object?> holder, Object pointer, Object? value) {
  switch (_find(holder, pointer)) {
    case (final Map<String, Object?> map, final String name):
      map[name] = value;
    case (final List<Object?> list, final String token):
      // One past the end is a place to add at.
      list.insert(_index(token, list.length + 1), value);
    default:
      throw StateError('$pointer is in no object and no list');
  }
}

Object? _remove(Map<String, Object?> holder, Object pointer) =>
    switch (_find(holder, pointer)) {
      (final Map<String, Object?> map, final String name)
          when map.containsKey(name) =>
        map.remove(name),
      (final List<Object?> list, final String token) => list.removeAt(
        _index(token, list.length),
      ),
      _ => throw StateError('$pointer names nothing'),
    };

int _index(String token, int length) {
  final int? index = int.tryParse(token);
  if (index == null || index < 0 || index >= length) {
    throw StateError('$token is no index below $length');
  }
  return index;
}
