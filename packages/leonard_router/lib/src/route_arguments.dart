library;

/// The most `toJson()` calls that stand inside one another on one path.
///
/// A `toJson()` whose result holds a new object with a `toJson()` each time
/// has no end, and comparing values by identity cannot see that.
const int _maxNestedToJsonCalls = 16;

/// Turns a route's [arguments] into data that can always be shown.
///
/// Null, a [bool], a [String], a finite number and an enum with no `toJson()`
/// are returned as they are. A [List] or a [Set] becomes a list, and a [Map]
/// whose keys are all strings a map, of their converted items. An object or an
/// enum with a `toJson()` becomes the conversion of what that returns, and the
/// returned value is not asked for its own.
///
/// Anything else becomes its type name in angle brackets, such as
/// `<DateTime>`. So does a value whose own code throws while it is read, a
/// value met again inside itself, and an object met inside the results of 16
/// other `toJson()` calls. Only that value is replaced, never what holds it.
///
/// A `toJson` counts only when reading it gives an `Object? Function()`. An
/// [Iterable] that is neither a [List] nor a [Set] is never read, because a
/// lazy one runs app code and may have no end.
Object? routeArgumentsAsData(Object? arguments) => _asData(arguments);

// The data for [value], which stands inside [outer] and inside the results of
// [calls] `toJson()` calls. A value that a `toJson()` [returned] is not asked
// for its own.
//
// Each `try` here stands around the reading of one value and never around the
// conversion of what it holds, so a bad item costs only itself.
Object? _asData(
  Object? value, {
  _Enclosing? outer,
  int calls = 0,
  bool returned = false,
}) {
  switch (value) {
    case null || bool() || String():
      return value;
    case num():
      return value.isFinite ? value : _typeName(value);
  }
  if (_isInsideItself(value, outer)) return _typeName(value);
  final _Enclosing inside = _Enclosing(value, outer);

  // A collection is copied before anything in it is converted, because a
  // `toJson()` in it may change it.
  switch (value) {
    case Enum():
      break;
    case List<Object?>() || Set<Object?>():
      final List<Object?> items;
      try {
        items = <Object?>[...value as Iterable<Object?>];
      } catch (_) {
        return _typeName(value);
      }
      return <Object?>[
        for (final Object? item in items)
          _asData(item, outer: inside, calls: calls),
      ];
    case Map<Object?, Object?>():
      final List<MapEntry<Object?, Object?>> entries;
      try {
        entries = <MapEntry<Object?, Object?>>[...value.entries];
      } catch (_) {
        return _typeName(value);
      }
      if (entries.every((entry) => entry.key is String)) {
        return <String, Object?>{
          for (final MapEntry<Object?, Object?>(:key, value: item) in entries)
            key as String: _asData(item, outer: inside, calls: calls),
        };
      }
  }

  final Object? result;
  try {
    final Object? Function()? toJson = _toJsonOf(value);
    if (toJson == null) return value is Enum ? value : _typeName(value);
    if (returned || calls == _maxNestedToJsonCalls) return _typeName(value);
    result = toJson();
  } catch (_) {
    return _typeName(value);
  }
  return _asData(result, outer: inside, calls: calls + 1, returned: true);
}

String _typeName(Object value) => '<${value.runtimeType}>';

bool _isInsideItself(Object value, _Enclosing? outer) {
  for (_Enclosing? link = outer; link != null; link = link.outer) {
    if (identical(link.value, value)) return true;
  }
  return false;
}

// Reads the method and does not call it, so that a NoSuchMethodError thrown
// inside it is not taken for a missing method.
Object? Function()? _toJsonOf(Object value) {
  final Object? method;
  try {
    method = (value as dynamic).toJson;
  } on NoSuchMethodError {
    return null;
  }
  return method is Object? Function() ? method : null;
}

// One value that another stands inside, and those outside that one. A chain
// belongs to one path, so a value held in two places is shown in both.
final class _Enclosing {
  const _Enclosing(this.value, this.outer);

  final Object value;
  final _Enclosing? outer;
}
