import 'dart:convert';

/// Result of [encodeWithBudget]: the JSON string to embed in the
/// response, the byte length of that string, and a `truncated` flag
/// indicating whether the original fragment fit within `budget` bytes.
class BudgetedJson {
  const BudgetedJson({
    required this.json,
    required this.bytes,
    required this.truncated,
  });

  /// JSON-encoded payload to embed in the response. When [truncated] is
  /// `true`, this is a marker object rather than the original fragment.
  final String json;

  /// UTF-8 byte length of [json].
  final int bytes;

  /// `true` when the original fragment exceeded `budget` and has been
  /// replaced with a truncation marker.
  final bool truncated;
}

/// JSON-encode [fragment]; if the encoded form exceeds [budget] bytes
/// (UTF-8), return a truncation-marker object instead.
///
/// Marker shape (PRD §11.4): `{"_truncated": true, "originalBytes": N,
/// "budgetBytes": M}`. The marker itself is well below any sane budget
/// so callers do not have to handle a marker that itself overruns.
BudgetedJson encodeWithBudget(Map<String, Object?> fragment, int budget) {
  final String raw = jsonEncode(fragment);
  final int rawBytes = utf8.encode(raw).length;
  if (rawBytes <= budget) {
    return BudgetedJson(json: raw, bytes: rawBytes, truncated: false);
  }
  final String marker = jsonEncode(<String, Object?>{
    '_truncated': true,
    'originalBytes': rawBytes,
    'budgetBytes': budget,
  });
  return BudgetedJson(
    json: marker,
    bytes: utf8.encode(marker).length,
    truncated: true,
  );
}

/// Default core fragment serialized budget, in bytes.
///
/// PRD §11.4's original 4KB default was sized for `sample_app`; real screens
/// such as the DevTools panel exceed it. A session can override it, and this
/// larger default keeps those observations useful.
const int kCoreBudgetBytes = 32768;

/// JSON-encode a core observation [fragment] under [budget], degrading rather
/// than vanishing when the encoded form is too large.
///
/// `routes`, `route_layers`, `errors`, `stability`, and `screenshot_png_b64`
/// (when present) are retained. Only `semantics` is pruned, from the tail.
/// Semantics capture serializes depth-first preorder, so tail removal drops
/// descendants before their ancestors. The one exception: the record of each
/// route layer's scoping `node` is kept, so every layer still names a record
/// (records are flat, keyed by id, so a kept record needs no ancestors). The
/// nodes inside a layer are not kept, and the top layer (a dialog or sheet)
/// sits at the tail, so its contents are the first to go.
/// Truncation metadata rides alongside the surviving fragment. If the required
/// metadata alone exceeds an unrealistically small budget, it is still
/// returned so consumers never lose the core observation entirely.
///
/// Each record is measured once and the reply is encoded once at the end, so
/// the cost of a cut grows with the number of records.
BudgetedJson encodeCoreWithBudget(Map<String, Object?> fragment, int budget) {
  final String raw = jsonEncode(fragment);
  final int originalBytes = utf8.encode(raw).length;
  if (originalBytes <= budget) {
    return BudgetedJson(json: raw, bytes: originalBytes, truncated: false);
  }

  final Object? rawSemantics = fragment['semantics'];
  final List<Object?> semantics = rawSemantics is List
      ? List<Object?>.from(rawSemantics)
      : <Object?>[];
  // The fragment comes off the wire, and the typed model passes over a
  // `route_layers` that is no list, so the cut does too.
  final Object? rawLayers = fragment['route_layers'];
  final Set<Object?> layerNodes = <Object?>{
    if (rawLayers is List)
      for (final Object? l in rawLayers)
        if (l is Map) l['node'],
  };
  final Map<String, Object?> degraded = <String, Object?>{
    ...fragment,
    'semantics': const <Object?>[],
    '_truncated': true,
    'originalBytes': originalBytes,
    'budgetBytes': budget,
    'droppedNodes': 0,
  };
  // Everything but the records, their commas and the digits of droppedNodes,
  // whose placeholder 0 is the one byte taken off.
  final int restBytes = utf8.encode(jsonEncode(degraded)).length - 1;
  final List<int> recordBytes = <int>[
    for (final Object? r in semantics) utf8.encode(jsonEncode(r)).length,
  ];
  int keptBytes = recordBytes.fold<int>(0, (int a, int b) => a + b);
  int kept = semantics.length;
  int droppedNodes = 0;
  int replyBytes() =>
      restBytes +
      keptBytes +
      (kept > 1 ? kept - 1 : 0) +
      droppedNodes.toString().length;

  // Records before `end` are untouched; layer records passed on the way are
  // kept, last one first.
  int end = semantics.length;
  final List<Object?> keptTail = <Object?>[];
  while (end > 0 && replyBytes() > budget) {
    end--;
    final Object? r = semantics[end];
    if (r is Map && layerNodes.contains(r['id'])) {
      keptTail.add(r);
      continue;
    }
    keptBytes -= recordBytes[end];
    kept--;
    droppedNodes++;
  }
  degraded['semantics'] = <Object?>[
    ...semantics.take(end),
    ...keptTail.reversed,
  ];
  degraded['droppedNodes'] = droppedNodes;
  final String encoded = jsonEncode(degraded);
  return BudgetedJson(
    json: encoded,
    bytes: utf8.encode(encoded).length,
    truncated: true,
  );
}

/// Default per-extension observation budget, in bytes.
const int kDefaultExtensionBudgetBytes = 1024;

/// Total cap on the sum of per-extension observation budgets, in bytes.
const int kExtensionBudgetTotalCapBytes = 2048;

/// Compute the effective per-extension budget map.
///
/// For each namespace in [namespaces] (registration order), the
/// effective budget is `requested[ns]` if present, otherwise [defaultPer].
/// If the sum of effective budgets exceeds [totalCap], every entry is
/// scaled down by `totalCap / sum` (floor) so the sum no longer exceeds
/// the cap.
Map<String, int> distributeExtensionBudgets(
  Map<String, int> requested,
  List<String> namespaces, {
  int defaultPer = kDefaultExtensionBudgetBytes,
  int totalCap = kExtensionBudgetTotalCapBytes,
}) {
  final Map<String, int> effective = <String, int>{
    for (final String ns in namespaces) ns: requested[ns] ?? defaultPer,
  };
  final int sum = effective.values.fold<int>(0, (int a, int b) => a + b);
  if (sum <= totalCap) {
    return Map<String, int>.unmodifiable(effective);
  }
  final double scale = totalCap / sum;
  return Map<String, int>.unmodifiable(<String, int>{
    for (final MapEntry<String, int> e in effective.entries)
      e.key: (e.value * scale).floor(),
  });
}

/// Cuts the observation [value] of one host to its byte budgets, before it is
/// typed.
///
/// The core members, which are every member but `extensions`, go through
/// [encodeCoreWithBudget] with [coreBudgetBytes], or [kCoreBudgetBytes] when
/// that is null. Each extension's fragment goes through [encodeWithBudget] with
/// its share from [distributeExtensionBudgets] over [namespaces], which are
/// those of the host's handshake in its order. An extension that [namespaces]
/// does not list gets [kDefaultExtensionBudgetBytes].
///
/// A [value] with no `semantics` list comes from a host with no screen and is
/// returned as it is. An `extensions` member or a fragment that is no map is
/// passed on, because the typed model tolerates both. [value] and everything
/// in it are left unchanged.
Map<String, dynamic> cutObservation(
  Map<String, dynamic> value, {
  required List<String> namespaces,
  int? coreBudgetBytes,
}) {
  if (value['semantics'] is! List) return value;

  final Map<String, dynamic> core = <String, dynamic>{...value}
    ..remove('extensions');
  final BudgetedJson coreCut = encodeCoreWithBudget(
    core,
    coreBudgetBytes ?? kCoreBudgetBytes,
  );
  final Map<String, dynamic> out = coreCut.truncated
      ? jsonDecode(coreCut.json) as Map<String, dynamic>
      : core;

  if (!value.containsKey('extensions')) return out;
  final Object? extensions = value['extensions'];
  if (extensions is! Map) {
    out['extensions'] = extensions;
    return out;
  }
  final Map<String, int> shares = distributeExtensionBudgets(
    const <String, int>{},
    namespaces,
  );
  out['extensions'] = <String, dynamic>{
    for (final MapEntry<String, dynamic> e
        in extensions.cast<String, dynamic>().entries)
      e.key: _cutFragment(
        e.value,
        shares[e.key] ?? kDefaultExtensionBudgetBytes,
      ),
  };
  return out;
}

Object? _cutFragment(Object? fragment, int budget) {
  if (fragment is! Map) return fragment;
  final BudgetedJson cut = encodeWithBudget(
    fragment.cast<String, Object?>(),
    budget,
  );
  return cut.truncated ? jsonDecode(cut.json) : fragment;
}
