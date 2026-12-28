/// Places in an observation, and what stands at them.
///
/// A place is named by its path, a JSON pointer (RFC 6901) into the document
/// that a host sends. The path of the document itself is the empty string.
library;

/// The path of the document itself.
const String kDocumentPath = '';

/// What an extension or a part of one says of its failure.
typedef ObservationError = ({String message, String context});

/// Whether [value] has children, or could have: a map or a list, also an empty
/// one.
bool isBranch(Object? value) => value is Map || value is List;

/// The children of [value] by name, in order: the members of a map, the items
/// of a list, each named by its position, and none for anything else.
Iterable<(String name, Object? value)> childrenOf(Object? value) =>
    switch (value) {
      final Map<Object?, Object?> map => <(String, Object?)>[
        for (final MapEntry<Object?, Object?> member in map.entries)
          ('${member.key}', member.value),
      ],
      final List<Object?> list => <(String, Object?)>[
        for (final (int index, Object? item) in list.indexed) ('$index', item),
      ],
      _ => const <(String, Object?)>[],
    };

/// The path of the child [name] of what stands at [parent].
String childPath(String parent, String name) =>
    // The tilde first: the other way round would escape that of a `~1`.
    '$parent/${name.replaceAll('~', '~0').replaceAll('/', '~1')}';

/// What stands at [path] in [document], or null when nothing does. A null that
/// stands there is a record that holds it.
({Object? value})? valueAt(Object? document, String path) {
  Object? value = document;
  for (final String name in _namesIn(path)) {
    switch (value) {
      case final Map<Object?, Object?> map when map.containsKey(name):
        value = map[name];
      case final List<Object?> list:
        final int? index = _position.hasMatch(name) ? int.tryParse(name) : null;
        if (index == null || index >= list.length) return null;
        value = list[index];
      default:
        return null;
    }
  }
  return (value: value);
}

/// The error to show for [value], which stands at [path], or null when it is
/// data.
///
/// A host puts the failure of a whole extension in the member `error` of its
/// namespace, and that of one part in a member `error-<n>`, wherever the part
/// stood. A member of such a name is an error when it has a `message` and a
/// `context`, which a host always writes. An app may have a member of that name
/// with another shape, and that is data.
///
/// A namespace that failed whole shows the error too, so that it is seen while
/// the namespace is closed.
ObservationError? errorAt(String path, Object? value) {
  final List<String> names = _namesIn(path);
  return switch (names) {
    [_] => value is Map ? _errorOf(value['error']) : null,
    [_, 'error'] => _errorOf(value),
    [_, ..., final String name] when _partName.hasMatch(name) => _errorOf(
      value,
    ),
    _ => null,
  };
}

ObservationError? _errorOf(Object? value) => switch (value) {
  {'message': final String message, 'context': final String context} => (
    message: message,
    context: context,
  ),
  _ => null,
};

/// The names on the way from the document to [path].
List<String> _namesIn(String path) => <String>[
  // What stands before the first slash is the document.
  for (final String token in path.split('/').skip(1))
    // This order: the other way round would read `~01` as a slash.
    token.replaceAll('~1', '/').replaceAll('~0', '~'),
];

final RegExp _partName = RegExp(r'^error-\d+$');

/// A position has no sign and no leading zero, which [int.tryParse] would take.
final RegExp _position = RegExp(r'^(0|[1-9][0-9]*)$');
