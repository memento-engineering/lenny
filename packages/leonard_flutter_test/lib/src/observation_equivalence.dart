library;

import 'package:flutter_test/flutter_test.dart';

/// Asserts that two replies of protocol version 3 agree: in the `semantics` and
/// `errors` of the core, in `stability`, and in every other fragment that
/// [legacy] files in its `document`.
///
/// Each is the `value` of a reply. Fails when either has no `document` with a
/// `core`.
void assertObservationEquivalent(
  Map<String, Object?> legacy,
  Map<String, Object?> perception,
) {
  final Map<String, Object?> legacyDocument = _documentOf(legacy, 'legacy');
  final Map<String, Object?> perceptionDocument = _documentOf(
    perception,
    'perception',
  );
  final Map<Object?, Object?> legacyCore = legacyDocument['core']! as Map;
  final Map<Object?, Object?> perceptionCore =
      perceptionDocument['core']! as Map;
  for (final field in const <String>['semantics', 'errors']) {
    expect(
      perceptionCore[field],
      equals(legacyCore[field]),
      reason:
          'core field "$field" must match between '
          'legacy and perception paths',
    );
  }
  expect(
    perception['stability'],
    equals(legacy['stability']),
    reason: '"stability" must match between legacy and perception paths',
  );
  for (final ns in legacyDocument.keys) {
    if (ns == 'core') continue;
    expect(
      perceptionDocument[ns],
      equals(legacyDocument[ns]),
      reason:
          'extension "$ns" fragment must match between '
          'legacy and perception paths',
    );
  }
}

/// The `document` of [reply], which must be a map that holds a `core` map.
Map<String, Object?> _documentOf(Map<String, Object?> reply, String path) {
  final Object? document = reply['document'];
  expect(
    document,
    isA<Map<Object?, Object?>>(),
    reason: 'the $path reply needs a "document"',
  );
  final Map<String, Object?> fragments = (document! as Map)
      .cast<String, Object?>();
  expect(
    fragments['core'],
    isA<Map<Object?, Object?>>(),
    reason: 'the document of the $path reply needs a "core"',
  );
  return fragments;
}
