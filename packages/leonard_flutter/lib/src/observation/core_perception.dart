library;

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';

/// Perception-native projection of the binding-assembled core fragment
/// (PRD §9.2): `semantics`, `routes`, `errors`, `stability`, and the
/// optional `screenshot_png_b64`.
///
/// Core is NOT a registered [LeonardExtension] — its fragment must sit at
/// the response top level, not nested under `extensions.<ns>`. Therefore core
/// deliberately does NOT flow through the binding's generic extension
/// observation loop (which emits `extensions.<ns>`). Instead the binding builds
/// the core [Component] from [buildCorePerceptionComponent] and reads it with
/// its `PerceptionReader` at the top level.
///
/// Each list and map is a [JsonData], which shows it element by element, and
/// the screenshot is a [Field]. Values and key order are kept, so feeding the
/// SAME already-computed primitives [CoreFragmentValues] carries yields a
/// fragment that is deep-equal AND byte-equal to [CoreFragmentValues.toMap].
class CorePerception extends StatelessComponent {
  /// Captures the already-computed core primitives so the [Node] is built
  /// from the identical values [CoreFragmentValues] assembles into its map.
  const CorePerception({
    super.key,
    required this.semantics,
    required this.routes,
    this.routeLayers = const <Map<String, Object?>>[],
    required this.errors,
    required this.stability,
    this.screenshot,
  });

  /// `captureSemantics()` output, verbatim.
  final List<Map<String, Object>> semantics;

  /// `routeStackProvider`/`bestEffortRouteStack` output, verbatim.
  /// Deprecated on the wire in favor of [routeLayers].
  final List<String> routes;

  /// The route layers on screen, top-most last, verbatim.
  final List<Map<String, Object?>> routeLayers;

  /// `errors.map((e) => e.toJson()).toList()` output, verbatim.
  final List<Map<String, Object?>> errors;

  /// `stability.toJson()` map, verbatim.
  final Map<String, Object?> stability;

  /// Base64 PNG — only present when a screenshot was requested AND captured.
  final String? screenshot;

  @override
  Component build(BuildContext context) => Node(
    'core',
    children: <Component>[
      JsonData('semantics', semantics),
      JsonData('routes', routes),
      JsonData('route_layers', routeLayers),
      JsonData('errors', errors),
      JsonData('stability', stability),
      if (screenshot != null) Field('screenshot_png_b64', screenshot),
    ],
  );
}

/// Builds the core perception [Component] from already-computed primitives.
///
/// The returned `Node('core', …)`'s child order is exactly the key order
/// [CoreFragmentValues.toMap] emits (semantics, routes, route_layers, errors,
/// stability,
/// then the optional screenshot), so the serialized fragment is byte-identical
/// to that map. The `screenshot_png_b64` field is OMITTED (not present as a
/// null) when [screenshot] is null, mirroring [CoreFragmentValues.toMap] which
/// only adds the key when a capture succeeds.
Component buildCorePerceptionComponent({
  required List<Map<String, Object>> semantics,
  required List<String> routes,
  List<Map<String, Object?>> routeLayers = const <Map<String, Object?>>[],
  required List<Map<String, Object?>> errors,
  required Map<String, Object?> stability,
  String? screenshot,
}) => CorePerception(
  semantics: semantics,
  routes: routes,
  routeLayers: routeLayers,
  errors: errors,
  stability: stability,
  screenshot: screenshot,
);
