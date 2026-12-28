/// Typed harness-side mirror of the observation bundle returned by
/// `ext.leonard.core.get_stable_observation` (PRD §11.1, §11.3).
///
/// The `value` of a host's reply, which [Observation.fromWire] reads, is:
/// ```json
/// {
///   "document": {
///     "core": {
///       "semantics": [ {id, role, label?, state?, actions?, rect}, ... ],
///       "route_layers": [ {node, name}, ... ],
///       "errors": [ {seq, message, frames, wallClockOffsetMs}, ... ]
///     },
///     "<namespace>": <extension-fragment-data>,
///     ...
///   },
///   "stability": { policy, terminated_by, duration_ms,
///                  framework_busy, extensions_busy: [...] },
///   "screenshot_png_b64"?: "..."
/// }
/// ```
///
/// The document files each fragment under the namespace that owns it. A host
/// with no screen sends no `core`, and a host that does not settle sends no
/// `stability`.
///
/// On the harness side `document.core` becomes a [CoreFragment] and every
/// other fragment an [ExtensionFragment], so the rest of the harness can talk
/// in `Observation { core, extensions, stability }` terms (PRD §11.1).
///
/// All types are `@immutable`, JSON round-trippable, and value-equal.
library;

import 'package:meta/meta.dart';

import '../json_value.dart';

/// Top-level typed observation bundle.
@immutable
class Observation {
  const Observation({
    required this.core,
    required this.extensions,
    required this.stability,
    this.screenshot,
  });

  /// Empty prior used as the "previous observation" on the first turn.
  factory Observation.empty() => Observation(
    core: CoreFragment.empty,
    extensions: const <String, ExtensionFragment>{},
    stability: StabilityMetadata.empty,
  );

  /// Types the [value] of a host's reply. Tolerant of a missing or malformed
  /// part: an absent `core` gives an empty core, and a record that cannot be
  /// read is passed over.
  factory Observation.fromWire(Map<String, dynamic> value) {
    final Object? rawDocument = value['document'];
    final Map<dynamic, dynamic> document = rawDocument is Map
        ? rawDocument
        : const <dynamic, dynamic>{};
    final Object? rawCore = document['core'];
    final Map<dynamic, dynamic> core = rawCore is Map
        ? rawCore
        : const <dynamic, dynamic>{};
    return Observation(
      core: CoreFragment(
        routeLayers: _decodeRouteLayers(core['route_layers']),
        nodes: _decodeNodes(core['semantics']),
        errors: _decodeErrors(core['errors']),
      ),
      extensions: _decodeExtensions(<dynamic, dynamic>{
        for (final MapEntry<dynamic, dynamic> e in document.entries)
          if (e.key != 'core') e.key: e.value,
      }),
      stability: _decodeStability(value['stability']),
      screenshot: _decodeScreenshot(value['screenshot_png_b64']),
    );
  }

  /// Decodes the typed form: what [toJson] writes, and what an older run
  /// recorded in that form. A host's reply is read by [Observation.fromWire].
  ///
  /// Tolerant of a missing or malformed part, as [Observation.fromWire] is.
  /// The core's `nodes` are a map or a list of records. Every other member is
  /// passed over, such as the `routeStack` an older run recorded in its core.
  factory Observation.fromJson(Map<String, dynamic> j) {
    final Object? rawCore = j['core'];
    final Map<dynamic, dynamic> core = rawCore is Map
        ? rawCore
        : const <dynamic, dynamic>{};
    return Observation(
      core: CoreFragment(
        routeLayers: _decodeRouteLayers(core['routeLayers']),
        nodes: _decodeNodes(core['nodes']),
        errors: _decodeErrors(core['errors']),
      ),
      extensions: _decodeExtensions(j['extensions']),
      stability: _decodeStability(j['stability']),
      screenshot: _decodeScreenshot(j['screenshot_png_b64']),
    );
  }

  /// Core fragment (route layers, semantics nodes, runtime errors).
  final CoreFragment core;

  /// Extension fragments keyed by namespace.
  final Map<String, ExtensionFragment> extensions;

  /// Stability metadata block from the binding.
  final StabilityMetadata stability;

  /// Optional base64-encoded PNG screenshot. Present only when the binding
  /// reports `screenshot_png_b64`. Carried through to providers
  /// gated on `capabilities.vision`.
  final String? screenshot;

  Map<String, dynamic> toJson() {
    final List<String> sortedKeys = extensions.keys.toList()..sort();
    return <String, dynamic>{
      'core': core.toJson(),
      'extensions': <String, dynamic>{
        for (final String k in sortedKeys) k: extensions[k]!.toJson(),
      },
      'stability': stability.toJson(),
      if (screenshot != null) 'screenshot_png_b64': screenshot,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is Observation &&
      core == other.core &&
      jsonValuesEqual(extensions, other.extensions) &&
      stability == other.stability &&
      screenshot == other.screenshot;

  @override
  int get hashCode =>
      Object.hash(core, jsonValueHash(extensions), stability, screenshot);
}

/// Core fragment: route layers + semantics nodes (id-keyed) + recent errors.
@immutable
class CoreFragment {
  const CoreFragment({
    this.routeLayers = const <RouteLayer>[],
    required this.nodes,
    required this.errors,
  });

  static const CoreFragment empty = CoreFragment(
    nodes: <int, SemanticsNode>{},
    errors: <RuntimeError>[],
  );

  /// The route layers on screen, top-most last, as accessibility services
  /// see them (the binding's `route_layers`). Each names the semantics node
  /// that scopes the route and, when the app or framework gives one, the
  /// route's announced name. This is what the user can reach, not the app's
  /// navigation: a modal barrier hides the routes beneath it, so under a
  /// dialog only the dialog is a layer. Location, path and history come from
  /// a navigation extension such as `router`.
  final List<RouteLayer> routeLayers;

  /// Captured semantics nodes keyed by stable id.
  final Map<int, SemanticsNode> nodes;

  /// Runtime errors observed since the last cursor.
  final List<RuntimeError> errors;

  Map<String, dynamic> toJson() {
    final List<int> sortedIds = nodes.keys.toList()..sort();
    return <String, dynamic>{
      'routeLayers': routeLayers.map((RouteLayer l) => l.toJson()).toList(),
      'nodes': <String, dynamic>{
        for (final int id in sortedIds) id.toString(): nodes[id]!.toJson(),
      },
      'errors': errors.map((RuntimeError e) => e.toJson()).toList(),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is CoreFragment &&
      _listEq(routeLayers, other.routeLayers) &&
      _mapEq(nodes, other.nodes) &&
      _listEq(errors, other.errors);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(routeLayers),
    Object.hashAllUnordered(
      nodes.entries.map(
        (MapEntry<int, SemanticsNode> e) => Object.hash(e.key, e.value),
      ),
    ),
    Object.hashAll(errors),
  );
}

/// One route layer on screen: the semantics node that scopes a route (a page,
/// dialog, popup menu, sheet, drawer, dropdown or search) and its announced
/// name.
///
/// [node] is the scoping node's stable id, the same id the node has in
/// `nodes`. A new route gets a new scoping node, so a push shows as a changed
/// [node] even when neither route is named. [name] is null
/// when nothing in the scope names the route, as with a page with no app bar
/// title, or an iOS or macOS page whose Material app bar title does not name
/// the route.
///
/// Layers are the routes the user can reach, not the route stack: a modal
/// barrier hides the routes beneath it from semantics, so under a dialog or
/// modal sheet that dialog or sheet is the only layer.
@immutable
class RouteLayer {
  const RouteLayer({required this.node, this.name});

  /// Decodes `{node, name?}`; null when `node` is not an integer.
  static RouteLayer? tryFromJson(Map<String, dynamic> j) {
    final Object? node = j['node'];
    if (node is! num) return null;
    final Object? name = j['name'];
    return RouteLayer(node: node.toInt(), name: name is String ? name : null);
  }

  /// Stable id of the semantics node that scopes the route.
  final int node;

  /// The route's announced name, or null.
  final String? name;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'node': node,
    'name': name,
  };

  @override
  bool operator ==(Object other) =>
      other is RouteLayer && node == other.node && name == other.name;

  @override
  int get hashCode => Object.hash(node, name);
}

/// One semantics node from the captured tree.
///
/// Schema mirrors what the `SemanticsCapture` emits:
/// `{id, role, label?, identifier?, value?, hint?, state?, actions?, rect}`.
/// `rect` is a four-int list `[left, top, right, bottom]` in physical pixels.
///
/// `identifier` is the stable, locale-independent key from
/// `Semantics(identifier:)` — preferred for addressing a node across
/// locales/sessions, while `label` (rendered text) is what the model reads to
/// understand what the node is. `value` is a node's current contents — a text
/// field's text, or masked bullets for a secure field. `hint` is the node's
/// tooltip when it also has a rendered label; when a node has ONLY a tooltip
/// (an icon-only button) the host promotes that tooltip into `label`, so the
/// model reads one field for meaning. All four are empty when absent.
@immutable
class SemanticsNode {
  const SemanticsNode({
    required this.id,
    required this.role,
    required this.label,
    required this.state,
    required this.actions,
    required this.rect,
    this.identifier = '',
    this.value = '',
    this.hint = '',
    this.scroll,
  });

  /// Decode a record. Returns `null` if `id` or `rect` is malformed; this
  /// keeps the harness defensive against partial wire payloads.
  static SemanticsNode? tryFromJson(Map<String, dynamic> j) {
    final Object? rawId = j['id'];
    if (rawId is! int) return null;
    final Object? rawRect = j['rect'];
    if (rawRect is! List || rawRect.length != 4) return null;
    final List<int> rect = <int>[];
    for (final Object? e in rawRect) {
      if (e is! num) return null;
      rect.add(e.toInt());
    }
    final Object? rawRole = j['role'];
    final Object? rawLabel = j['label'];
    final Object? rawIdentifier = j['identifier'];
    final Object? rawValue = j['value'];
    final Object? rawHint = j['hint'];
    final Object? rawState = j['state'];
    final Object? rawActions = j['actions'];
    final Object? rawScroll = j['scroll'];
    Map<String, int>? scroll;
    if (rawScroll is Map) {
      final Map<String, int> m = <String, int>{};
      rawScroll.forEach((Object? k, Object? v) {
        if (k is String && v is num) m[k] = v.toInt();
      });
      if (m.isNotEmpty) scroll = Map<String, int>.unmodifiable(m);
    }
    return SemanticsNode(
      id: rawId,
      role: rawRole is String ? rawRole : '',
      label: rawLabel is String ? rawLabel : '',
      identifier: rawIdentifier is String ? rawIdentifier : '',
      value: rawValue is String ? rawValue : '',
      hint: rawHint is String ? rawHint : '',
      state: rawState is List
          ? List<String>.unmodifiable(rawState.whereType<String>())
          : const <String>[],
      actions: rawActions is List
          ? List<String>.unmodifiable(rawActions.whereType<String>())
          : const <String>[],
      rect: List<int>.unmodifiable(rect),
      scroll: scroll,
    );
  }

  final int id;
  final String role;
  final String label;

  /// Stable, locale-independent key from `Semantics(identifier:)`. Empty when
  /// the app sets none. Preferred for addressing a node; not a substitute for
  /// [label] when reasoning about what the node is.
  final String identifier;

  /// The node's current contents — a text field's text, or masked bullets for
  /// a secure field. Empty when the node has none. Lets the model read what is
  /// already typed instead of relying on the screenshot alone.
  final String value;

  /// The node's tooltip, when the node also carries a rendered [label]. Empty
  /// otherwise — a tooltip-only node has its tooltip promoted into [label] by
  /// the host, so this is never a duplicate of [label].
  final String hint;
  final List<String> state;
  final List<String> actions;

  /// Bounding rect as `[left, top, right, bottom]`.
  final List<int> rect;

  /// Scroll extent for scrollable nodes: `{pos, min?, max?}` in logical
  /// pixels. Null for non-scrollable nodes. Surfaced so the model can scroll
  /// deliberately (it can move `max - pos` further; `pos == max` is the end).
  final Map<String, int>? scroll;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'role': role,
    if (label.isNotEmpty) 'label': label,
    if (identifier.isNotEmpty) 'identifier': identifier,
    if (value.isNotEmpty) 'value': value,
    if (hint.isNotEmpty) 'hint': hint,
    if (state.isNotEmpty) 'state': List<String>.from(state),
    if (actions.isNotEmpty) 'actions': List<String>.from(actions),
    'rect': List<int>.from(rect),
    if (scroll != null && scroll!.isNotEmpty)
      'scroll': Map<String, int>.from(scroll!),
  };

  @override
  bool operator ==(Object other) =>
      other is SemanticsNode &&
      id == other.id &&
      role == other.role &&
      label == other.label &&
      identifier == other.identifier &&
      value == other.value &&
      hint == other.hint &&
      _listEq(state, other.state) &&
      _listEq(actions, other.actions) &&
      _listEq(rect, other.rect) &&
      _scrollEq(scroll, other.scroll);

  @override
  int get hashCode => Object.hash(
    id,
    role,
    label,
    identifier,
    value,
    hint,
    Object.hashAll(state),
    Object.hashAll(actions),
    Object.hashAll(rect),
    scroll == null
        ? null
        : Object.hashAllUnordered(
            scroll!.entries.map(
              (MapEntry<String, int> e) => '${e.key}=${e.value}',
            ),
          ),
  );
}

/// Order-insensitive equality for the optional `scroll` map.
bool _scrollEq(Map<String, int>? a, Map<String, int>? b) {
  if (a == null || b == null) return a == b;
  if (a.length != b.length) return false;
  for (final MapEntry<String, int> e in a.entries) {
    if (b[e.key] != e.value) return false;
  }
  return true;
}

/// One runtime error captured in the binding's error ring buffer.
@immutable
class RuntimeError {
  const RuntimeError({
    required this.seq,
    required this.message,
    required this.frames,
    required this.wallClockOffsetMs,
  });

  factory RuntimeError.fromJson(Map<String, dynamic> j) {
    final Object? rawSeq = j['seq'];
    final Object? rawMessage = j['message'];
    final Object? rawFrames = j['frames'];
    final Object? rawOffset = j['wallClockOffsetMs'];
    return RuntimeError(
      seq: rawSeq is int ? rawSeq : 0,
      message: rawMessage is String ? rawMessage : '',
      frames: rawFrames is List
          ? List<String>.unmodifiable(rawFrames.whereType<String>())
          : const <String>[],
      wallClockOffsetMs: rawOffset is int ? rawOffset : 0,
    );
  }

  final int seq;
  final String message;
  final List<String> frames;
  final int wallClockOffsetMs;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'seq': seq,
    'message': message,
    'frames': List<String>.from(frames),
    'wallClockOffsetMs': wallClockOffsetMs,
  };

  @override
  bool operator ==(Object other) =>
      other is RuntimeError &&
      seq == other.seq &&
      message == other.message &&
      _listEq(frames, other.frames) &&
      wallClockOffsetMs == other.wallClockOffsetMs;

  @override
  int get hashCode =>
      Object.hash(seq, message, Object.hashAll(frames), wallClockOffsetMs);
}

/// One extension's contribution to the observation bundle.
///
/// A reply holds the fragment at `document.<namespace>`, as a bare data map.
/// The harness wraps each one into [ExtensionFragment] with that namespace,
/// `data = bare-data-map`, and `deltaFriendly` driven by an opt-in
/// flag the extension can set under either `_delta_friendly` or
/// `delta_friendly` inside its data map. Default: `false` (i.e. the
/// differ falls back to `previous/current` opaque diffs — PRD §11.3).
@immutable
class ExtensionFragment {
  const ExtensionFragment({
    required this.namespace,
    required this.data,
    required this.deltaFriendly,
  });

  /// Decode a single extension fragment. [namespace] is the fragment's key in
  /// a reply's `document` or in the typed form's `extensions`; [raw] is
  /// whatever stands under it.
  factory ExtensionFragment.fromJson(String namespace, Object? raw) {
    Map<String, dynamic> data;
    bool deltaFriendly = false;
    if (raw is Map) {
      data = Map<String, dynamic>.from(raw);
      // Allow a richer envelope shape in case future work upgrades
      // the wire to carry an explicit envelope.
      final Object? envNs = data['namespace'];
      final Object? envData = data['data'];
      final Object? envDelta = data['delta_friendly'];
      if (envNs is String && envData is Map) {
        // Envelope shape — peel.
        data = Map<String, dynamic>.from(envData);
        if (envDelta is bool) deltaFriendly = envDelta;
      } else {
        // Bare shape — look for the per-fragment opt-in flags.
        final Object? flag = data['_delta_friendly'] ?? data['delta_friendly'];
        if (flag is bool) deltaFriendly = flag;
      }
    } else {
      data = const <String, dynamic>{};
    }
    return ExtensionFragment(
      namespace: namespace,
      data: Map<String, dynamic>.unmodifiable(data),
      deltaFriendly: deltaFriendly,
    );
  }

  final String namespace;
  final Map<String, dynamic> data;
  final bool deltaFriendly;

  Map<String, dynamic> toJson() {
    final List<String> sortedKeys = data.keys.toList()..sort();
    return <String, dynamic>{
      'namespace': namespace,
      'data': <String, dynamic>{for (final String k in sortedKeys) k: data[k]},
      'delta_friendly': deltaFriendly,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is ExtensionFragment &&
      namespace == other.namespace &&
      deltaFriendly == other.deltaFriendly &&
      jsonValuesEqual(data, other.data);

  @override
  int get hashCode =>
      Object.hash(namespace, deltaFriendly, jsonValueHash(data));
}

/// Subset of the binding's per-extension "busy at termination" descriptor.
@immutable
class ExtensionBusy {
  const ExtensionBusy({required this.namespace, this.reason, this.estMs});

  factory ExtensionBusy.fromJson(Map<String, dynamic> j) => ExtensionBusy(
    namespace: (j['namespace'] is String) ? j['namespace'] as String : '',
    reason: (j['reason'] is String) ? j['reason'] as String : null,
    estMs: (j['est_ms'] is int) ? j['est_ms'] as int : null,
  );

  final String namespace;
  final String? reason;
  final int? estMs;

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> m = <String, dynamic>{'namespace': namespace};
    if (reason != null) m['reason'] = reason;
    if (estMs != null) m['est_ms'] = estMs;
    return m;
  }

  @override
  bool operator ==(Object other) =>
      other is ExtensionBusy &&
      namespace == other.namespace &&
      reason == other.reason &&
      estMs == other.estMs;

  @override
  int get hashCode => Object.hash(namespace, reason, estMs);
}

/// Wire-typed mirror of the binding's stability block.
@immutable
class StabilityMetadata {
  const StabilityMetadata({
    required this.policy,
    required this.terminatedBy,
    required this.durationMs,
    required this.frameworkBusy,
    required this.extensionsBusy,
    this.settled,
  });

  static const StabilityMetadata empty = StabilityMetadata(
    policy: '',
    terminatedBy: '',
    durationMs: 0,
    frameworkBusy: <String, dynamic>{},
    extensionsBusy: <ExtensionBusy>[],
  );

  factory StabilityMetadata.fromJson(Map<String, dynamic> j) {
    final List<ExtensionBusy> busy = <ExtensionBusy>[];
    final Object? raw = j['extensions_busy'];
    if (raw is List) {
      for (final Object? e in raw) {
        if (e is Map) {
          busy.add(ExtensionBusy.fromJson(e.cast<String, dynamic>()));
        }
      }
    }
    return StabilityMetadata(
      policy: (j['policy'] is String) ? j['policy'] as String : '',
      terminatedBy: (j['terminated_by'] is String)
          ? j['terminated_by'] as String
          : '',
      durationMs: (j['duration_ms'] is int) ? j['duration_ms'] as int : 0,
      frameworkBusy: (j['framework_busy'] is Map)
          ? Map<String, dynamic>.unmodifiable(
              (j['framework_busy'] as Map).cast<String, dynamic>(),
            )
          : const <String, dynamic>{},
      extensionsBusy: List<ExtensionBusy>.unmodifiable(busy),
      settled: j['settled'] is bool ? j['settled'] as bool : null,
    );
  }

  final String policy;
  final String terminatedBy;
  final int durationMs;
  final Map<String, dynamic> frameworkBusy;
  final List<ExtensionBusy> extensionsBusy;

  /// Whether the app was quiet when the host's settle loop ended. False
  /// means a budget ran out first, so the observation may show a screen
  /// mid-animation. Null from a host that does not report it.
  final bool? settled;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'policy': policy,
    'terminated_by': terminatedBy,
    'duration_ms': durationMs,
    if (settled != null) 'settled': settled,
    'framework_busy': Map<String, dynamic>.from(frameworkBusy),
    'extensions_busy': extensionsBusy
        .map((ExtensionBusy p) => p.toJson())
        .toList(),
  };

  @override
  bool operator ==(Object other) =>
      other is StabilityMetadata &&
      policy == other.policy &&
      terminatedBy == other.terminatedBy &&
      durationMs == other.durationMs &&
      settled == other.settled &&
      jsonValuesEqual(frameworkBusy, other.frameworkBusy) &&
      _listEq(extensionsBusy, other.extensionsBusy);

  @override
  int get hashCode => Object.hash(
    policy,
    terminatedBy,
    durationMs,
    settled,
    jsonValueHash(frameworkBusy),
    Object.hashAll(extensionsBusy),
  );
}

// ---- helpers ----

/// Semantics records keyed by id, from a list of them or from a map whose
/// values they are.
Map<int, SemanticsNode> _decodeNodes(Object? raw) {
  final Iterable<Object?> records = switch (raw) {
    Map<dynamic, dynamic>() => raw.values,
    List<dynamic>() => raw,
    _ => const <Object?>[],
  };
  final Map<int, SemanticsNode> nodes = <int, SemanticsNode>{};
  for (final Object? record in records) {
    if (record is! Map) continue;
    final SemanticsNode? node = SemanticsNode.tryFromJson(
      record.cast<String, dynamic>(),
    );
    if (node != null) nodes[node.id] = node;
  }
  return Map<int, SemanticsNode>.unmodifiable(nodes);
}

List<RouteLayer> _decodeRouteLayers(Object? raw) {
  final List<RouteLayer> layers = <RouteLayer>[];
  if (raw is List) {
    for (final Object? l in raw) {
      if (l is! Map) continue;
      final RouteLayer? layer = RouteLayer.tryFromJson(
        l.cast<String, dynamic>(),
      );
      if (layer != null) layers.add(layer);
    }
  }
  return List<RouteLayer>.unmodifiable(layers);
}

List<RuntimeError> _decodeErrors(Object? raw) =>
    List<RuntimeError>.unmodifiable(<RuntimeError>[
      if (raw is List)
        for (final Object? e in raw)
          if (e is Map) RuntimeError.fromJson(e.cast<String, dynamic>()),
    ]);

Map<String, ExtensionFragment> _decodeExtensions(Object? raw) =>
    Map<String, ExtensionFragment>.unmodifiable(<String, ExtensionFragment>{
      if (raw is Map)
        for (final MapEntry<dynamic, dynamic> e in raw.entries)
          if (e.key case final String namespace)
            namespace: ExtensionFragment.fromJson(namespace, e.value),
    });

StabilityMetadata _decodeStability(Object? raw) => raw is Map
    ? StabilityMetadata.fromJson(raw.cast<String, dynamic>())
    : StabilityMetadata.empty;

String? _decodeScreenshot(Object? raw) => raw is String ? raw : null;

bool _listEq<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _mapEq<K, V>(Map<K, V> a, Map<K, V> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final K k in a.keys) {
    if (!b.containsKey(k)) return false;
    if (a[k] != b[k]) return false;
  }
  return true;
}
