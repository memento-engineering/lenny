/// The cached snapshot of a native app's accessibility tree — the raw material
/// the perception projection turns into the `native` observation fragment.
///
/// [NativeNode] carries the **canonical cross-host record schema**: the exact
/// same shape the Flutter semantics fragment emits, so an agent driving Flutter
/// vs native sees a byte-identical per-node record.
library;

import 'package:meta/meta.dart';

/// One perceived node of the native a11y tree, carrying the canonical
/// cross-host record schema.
///
/// `rect` is a 4-int `[left, top, right, bottom]` (NOT `{x,y,w,h}`, NOT
/// doubles). Optional fields are **omitted when empty** at serialization time
/// ([toRecord]), in the canonical key order
/// `id, role, rect, label?, identifier?, value?, state?, actions?, scroll?`.
@immutable
class NativeNode {
  /// Records one perceived node. [id]/[role]/[rect] are always present; the
  /// rest are optional. [a11yId] is the OS accessibility identifier — used as
  /// resolver tier 2 on Android / tier 1 on iOS and macOS AND surfaced on the
  /// wire as `identifier` (the stable,
  /// locale-proof addressing key, mirroring Flutter's `Semantics(identifier:)`).
  /// [xpath] stays selector-internal (never wired).
  const NativeNode({
    required this.id,
    required this.role,
    this.label,
    this.value,
    required this.rect,
    this.state = const <String>[],
    this.actions = const <String>[],
    this.scroll,
    this.a11yId,
    this.xpath,
    this.resourceId,
    this.platformType,
    this.depth,
    this.parentId,
  });

  /// Dense per-session int (NOT the raw a11y-id).
  final int id;

  /// Flutter-vocab role, e.g. `button`/`textfield`/`link`/`text`.
  final String role;

  /// Visible label (falls back to the a11y name when the label is empty).
  final String? label;

  /// Text-field contents / element value (masked bullets for a secure field).
  final String? value;

  /// `[left, top, right, bottom]` device-space ints.
  final List<int> rect;

  /// Carried for schema parity with Flutter; empty in the Appium backends.
  final List<String> state;

  /// Available actions (best-effort; may be empty in the Appium backends).
  final List<String> actions;

  /// Carried for schema parity with Flutter; null in the Appium backends.
  final Map<String, Object?>? scroll;

  /// Raw OS accessibility identifier — selector tier 2 on Android / tier 1 on
  /// iOS and macOS, and the source of the
  /// wire `identifier` field ([toRecord]). On iOS this is what
  /// `Semantics(identifier:)` lowers to, giving the brain the same stable,
  /// locale-proof addressing key on the native channel as on Flutter.
  final String? a11yId;

  /// Node's synthesized/derived XPath — selector tier 4 on Android / tier 3 on
  /// iOS and macOS.
  final String? xpath;

  /// Android `resource-id` (e.g. `com.android.chrome:id/bottom_sheet`), or null
  /// — on Apple platforms always null, since XCTest has no analogue (its
  /// `identifier` is already carried by [a11yId]).
  ///
  /// Like [xpath] this is IN-MEMORY ONLY and deliberately absent from
  /// [toRecord]: that record is the canonical cross-host schema and must stay
  /// byte-identical to the Flutter semantics fragment, which has no
  /// resource-id to emit. Adding it to the wire would break that parity for a
  /// key the model does not need — it addresses nodes by `identifier`/`label`.
  ///
  /// It exists for DART consumers, which is a different audience from the
  /// model. The motivating case: detecting a platform overlay whose only
  /// stable identifiers are resource-ids. Chrome's Touch-To-Fill sheet is
  /// matched by `touch_to_fill_sheet_title` / `bottom_sheet`, while everything
  /// human-readable on it — the title text, the content-desc, the per-row
  /// summary — LOCALISES, so string matching breaks on a non-English device.
  final String? resourceId;

  /// The unnormalized platform element type [role] was derived from:
  /// `XCUIElementTypeSecureTextField` on iOS and macOS, `android.widget.EditText`
  /// on Android. [role] folds a secure field and a plain field into the same
  /// `textfield`; this keeps the distinction. Null when the parser had none.
  ///
  /// In-memory only, for Dart consumers, like [resourceId]: not in [toRecord].
  final String? platformType;

  /// The element's depth in the platform source XML, where the root element is
  /// 0. Counted over the raw tree, so containers the parser drops still count
  /// and leave gaps: it orders nesting, it does not index kept nodes. Null when
  /// the parser had none.
  ///
  /// In-memory only, for Dart consumers, like [resourceId]: not in [toRecord].
  final int? depth;

  /// The [id] of this node's nearest KEPT ancestor in the same snapshot, or
  /// null when no ancestor was kept (a top-level node). Unlike [depth] it
  /// survives container filtering, so the kept nodes form a tree: a node's
  /// children are the nodes whose [parentId] is its [id].
  ///
  /// In-memory only, for Dart consumers, like [resourceId]: not in [toRecord].
  final int? parentId;

  /// Emits the canonical cross-host record, matching the Flutter `_Rec.toJson`
  /// key order EXACTLY: `id`/`role`/`rect` always present;
  /// `label`/`identifier`/`value`/`state`/`actions`/`scroll` OMITTED when
  /// null/empty. `identifier` carries [a11yId] (the stable addressing key);
  /// `xpath`, [resourceId], [platformType], [depth] and [parentId] are NOT
  /// emitted to the wire (selector-internal / Dart-consumer-only) and live on
  /// the in-memory node alone — the record must stay byte-identical to the
  /// Flutter semantics fragment.
  Map<String, Object?> toRecord() {
    final Map<String, Object?> m = <String, Object?>{
      'id': id,
      'role': role,
      'rect': rect,
    };
    if (label != null && label!.isNotEmpty) m['label'] = label;
    if (a11yId != null && a11yId!.isNotEmpty) m['identifier'] = a11yId;
    if (value != null && value!.isNotEmpty) m['value'] = value;
    if (state.isNotEmpty) m['state'] = state;
    if (actions.isNotEmpty) m['actions'] = actions;
    if (scroll != null) m['scroll'] = scroll;
    return m;
  }

  /// Whether [other] is a node that writes the same record, with lists and maps
  /// compared by their content.
  ///
  /// [xpath], [resourceId], [platformType], [depth] and [parentId] do not count,
  /// because [toRecord] does not carry them. Code that needs one of them to be
  /// the same compares it itself.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NativeNode && _sameContent(toRecord(), other.toRecord());

  @override
  int get hashCode => _contentHash(toRecord());
}

// The same rules as `jsonValuesEqual` and `jsonValueHash` in leonard_agent's
// `lib/src/json_value.dart`. This is a copy because leonard_agent must not be a
// runtime dependency of this package. A fix to one belongs in the other too.
bool _sameContent(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final Object? key in a.keys) {
      if (!b.containsKey(key)) return false;
      if (!_sameContent(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!_sameContent(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

// Agrees with [_sameContent]: the order of a map's entries does not count.
int _contentHash(Object? value) {
  if (value is Map) {
    return Object.hashAllUnordered(<int>[
      for (final MapEntry<Object?, Object?> entry in value.entries)
        Object.hash(entry.key, _contentHash(entry.value)),
    ]);
  }
  if (value is List) return Object.hashAll(value.map(_contentHash));
  return value.hashCode;
}

/// A point-in-time snapshot of the native app's flattened a11y tree.
@immutable
class NativeSnapshot {
  /// Records the [platform] (`ios`/`android`/`darwin`) and the flattened
  /// [nodes] in document order.
  const NativeSnapshot({required this.platform, required this.nodes});

  /// `ios` | `android` | `darwin`.
  final String platform;

  /// Flattened a11y tree, in document order. Each node has an [NativeNode.id] of
  /// its own within the snapshot.
  final List<NativeNode> nodes;
}
