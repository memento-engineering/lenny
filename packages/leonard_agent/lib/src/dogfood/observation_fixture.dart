/// Observation-fixture loader for the dogfood harness.
///
/// Reads a JSON file matching the binding's `core.get_stable_observation`
/// response shape and returns it as the canned observation the harness
/// installs into its binding fake. The shape is preserved verbatim — no
/// coupling to the typed `Observation` here; the fake speaks wire JSON
/// and the agent decodes it.
///
/// Note: this file imports `dart:io`. It lives under `lib/src/dogfood/`,
/// which the `tool/check_no_dart_io.sh` guard whitelists explicitly
/// (the dogfood subtree is private and not exported from
/// `lib/leonard_agent.dart`).
library;

import 'dart:convert';
import 'dart:io';

import 'package:meta/meta.dart';

import 'types.dart';

/// One canned observation payload, ready to be served by the binding
/// fake when the agent calls `core.get_stable_observation`.
class ObservationFixture {
  ObservationFixture._(this.path, this.body);

  /// Source path the fixture was loaded from. The literal string
  /// `'<empty>'` is used when [empty] constructs the fixture.
  final String path;

  /// Decoded top-level JSON object.
  final Map<String, dynamic> body;

  /// Load a fixture from disk. Throws [DogfoodConfigError] when the
  /// file is missing or the top-level JSON value is not an object.
  static Future<ObservationFixture> loadFromFile(String path) async {
    final File f = File(path);
    if (!await f.exists()) {
      throw DogfoodConfigError('observation fixture not found: $path');
    }
    final String text = await f.readAsString();
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (e) {
      throw DogfoodConfigError(
        'observation fixture is not valid JSON: $path (${e.message})',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw DogfoodConfigError(
        'observation fixture must be a JSON object at top level: $path',
      );
    }
    return ObservationFixture._(path, decoded);
  }

  /// Minimal empty observation — what the harness returns when no
  /// fixture is supplied. The agent's prompt assembler will note the
  /// scarcity but must not crash.
  static ObservationFixture empty() =>
      ObservationFixture._('<empty>', <String, dynamic>{
        'document': <String, dynamic>{
          'core': <String, dynamic>{
            'semantics': <dynamic>[],
            'route_layers': <dynamic>[],
            'errors': <dynamic>[],
          },
        },
      });

  /// Test-only constructor: build a fixture from an in-memory body
  /// without touching disk. The public constructor remains private to
  /// preserve the `loadFromFile` / `empty` factory contract; this
  /// `@visibleForTesting` factory is the documented seam used by
  /// `BindingVmServiceFake` and harness unit tests.
  @visibleForTesting
  static ObservationFixture forTest(String path, Map<String, dynamic> body) =>
      ObservationFixture._(path, body);
}
