library;

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';

import 'internals.dart';

/// Perception-native view of the Riverpod observation fragment.
///
/// Reads the SAME [LeonardProviderObserver] the extension holds, so the
/// derived lists are the extension's sole observation surface. Mirrors
/// `DioPerception`.
///
/// Note: this emits the FULL tree (no in-fragment truncation, no `truncated`
/// key). The binding's downstream `encodeWithBudget` is the single
/// truncation authority.
///
/// It does NOT flush the observer ring: `buildPerception()` takes no turn
/// argument. The extension's `prepareForObservation()` hook performs
/// `flushPendingAt` first (called by the binding before build), so this
/// build reads the already-drained ring.
class RiverpodPerception extends StatelessComponent {
  const RiverpodPerception(this._o);

  final LeonardProviderObserver _o;

  @override
  Component build(BuildContext ctx) {
    final List<String> ids = _o.live.keys.toList(growable: false);
    final List<Map<String, Object?>> ch = _o
        .recentChanges()
        .map((c) => c.toJson())
        .toList(growable: false);
    return Node(
      'riverpod',
      children: <Component>[
        JsonData('invalidatable_providers', ids),
        JsonData('recent_state_changes', ch),
      ],
    );
  }
}
