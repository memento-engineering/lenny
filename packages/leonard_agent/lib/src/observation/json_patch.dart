/// Applies the changes a host sends in place of a whole observation.
library;

/// Thrown by [applyJsonPatch] for a patch it cannot apply.
///
/// Deliberately NOT a [StateError], which the loop host reads as a lost
/// connection: the connection is healthy, and the patch does not fit.
class JsonPatchError extends Error {
  /// Creates an error that says in [message] what does not fit.
  JsonPatchError(this.message);

  /// What does not fit.
  final String message;

  @override
  String toString() => 'JsonPatchError: $message';
}

/// Applies [patch], a JSON Patch (RFC 6902), to a copy of the decoded JSON
/// [document] and returns that copy.
///
/// It knows the operations `add`, `remove`, `replace` and `move`. The result
/// shares no map and no list with [document] or [patch], and neither of them
/// is changed, also when this throws.
///
/// Throws [JsonPatchError] for any other operation, for a path that leads
/// nowhere, for a `remove` of the whole document, and for an operation that is
/// not a map with the members it needs. A member an operation does not use is
/// passed over.
Object? applyJsonPatch(Object? document, List<Object?> patch) {
  // One member around the document, so that every path has a parent. Its name
  // is empty, as is what stands before the first slash of a path.
  final Map<String, Object?> holder = <String, Object?>{'': _copy(document)};
  for (final Object? operation in patch) {
    if (operation is! Map) {
      throw JsonPatchError('an operation is no map: $operation');
    }
    final String path = _text(operation, 'path');
    switch (_text(operation, 'op')) {
      case 'add':
        _add(holder, path, _value(operation));
      case 'remove':
        if (path.isEmpty) {
          throw JsonPatchError('a remove of the whole document leaves none');
        }
        _remove(holder, path);
      case 'replace':
        _replace(holder, path, _value(operation));
      case 'move':
        final String from = _text(operation, 'from');
        // Before the removal: in a list the next element would take the place
        // of the moved one, and the path would lead into that.
        if (path.startsWith('$from/')) {
          throw JsonPatchError('"$from" cannot move into itself at "$path"');
        }
        _add(holder, path, _remove(holder, from));
      case final String other:
        throw JsonPatchError('unknown operation "$other"');
    }
  }
  return holder[''];
}

Object? _copy(Object? json) => switch (json) {
  Map() => <String, Object?>{
    for (final MapEntry<Object?, Object?> e in json.entries)
      '${e.key}': _copy(e.value),
  },
  List() => <Object?>[for (final Object? e in json) _copy(e)],
  _ => json,
};

String _text(Map<Object?, Object?> operation, String member) =>
    switch (operation[member]) {
      final String text => text,
      _ => throw JsonPatchError(
        'an operation has no string "$member": $operation',
      ),
    };

/// A copy of the `value` of [operation]: a later operation may change inside
/// what this one brings.
Object? _value(Map<Object?, Object?> operation) {
  if (!operation.containsKey('value')) {
    throw JsonPatchError('an operation has no "value": $operation');
  }
  return _copy(operation['value']);
}

void _add(Map<String, Object?> holder, String path, Object? value) {
  switch (_find(holder, path)) {
    case (final Map<String, Object?> map, final String name):
      map[name] = value;
    case (final List<Object?> list, '-'):
      list.add(value);
    case (final List<Object?> list, final String token):
      // One past the end is a place to add at.
      list.insert(_index(token, list.length + 1, path), value);
    default:
      throw _nowhere(path);
  }
}

void _replace(Map<String, Object?> holder, String path, Object? value) {
  switch (_find(holder, path)) {
    case (final Map<String, Object?> map, final String name)
        when map.containsKey(name):
      map[name] = value;
    case (final List<Object?> list, final String token):
      list[_index(token, list.length, path)] = value;
    default:
      throw _nowhere(path);
  }
}

/// Takes out what [path] names and returns it.
Object? _remove(Map<String, Object?> holder, String path) =>
    switch (_find(holder, path)) {
      (final Map<String, Object?> map, final String name)
          when map.containsKey(name) =>
        map.remove(name),
      (final List<Object?> list, final String token) => list.removeAt(
        _index(token, list.length, path),
      ),
      _ => throw _nowhere(path),
    };

/// The value that holds what [path] names, and its name or index in there.
(Object?, String) _find(Map<String, Object?> holder, String path) {
  if (path.isNotEmpty && !path.startsWith('/')) {
    throw JsonPatchError('the path "$path" does not start with a slash');
  }
  if (_badEscape.hasMatch(path)) {
    throw JsonPatchError('the path "$path" has a "~" before no 0 and no 1');
  }
  final List<String> tokens = <String>[
    for (final String token in path.split('/'))
      // This order: the other way round would read `~01` as a slash.
      token.replaceAll('~1', '/').replaceAll('~0', '~'),
  ];
  Object? parent = holder;
  for (final String token in tokens.take(tokens.length - 1)) {
    parent = switch (parent) {
      final Map<String, Object?> map when map.containsKey(token) => map[token],
      final List<Object?> list => list[_index(token, list.length, path)],
      _ => throw _nowhere(path),
    };
  }
  return (parent, tokens.last);
}

final RegExp _badEscape = RegExp('~(?![01])');

/// An index has no sign and no leading zero, which [int.tryParse] would take.
final RegExp _indexForm = RegExp(r'^(0|[1-9][0-9]*)$');

int _index(String token, int length, String path) {
  final int? index = _indexForm.hasMatch(token) ? int.tryParse(token) : null;
  if (index == null || index >= length) throw _nowhere(path);
  return index;
}

JsonPatchError _nowhere(String path) =>
    JsonPatchError('the path "$path" leads nowhere');
