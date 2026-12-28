library;

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:leonard_flutter/contract.dart' show ObservationTime;

import 'internals.dart';

/// Perception-native view of the Riverpod observation fragment.
///
/// Reads the SAME [LeonardProviderObserver] the extension holds, so the
/// derived lists are the extension's sole observation surface. Mirrors
/// `DioPerception`.
///
/// Note: this emits the FULL tree (no in-fragment truncation, no `truncated`
/// key), and the host sends the fragment whole.
/// The agent cuts what is over budget.
///
/// It stays mounted and is built at each observation. The observer records a
/// change when the container reports it, so a build only reads. It shows
/// nothing until the extension is initialized, and nothing while the observer
/// has neither a live provider nor a change.
class RiverpodPerception extends StatelessComponent {
  /// Reads the given observer while the given function says that the extension
  /// is initialized.
  const RiverpodPerception(this._o, this._isInitialized);

  final LeonardProviderObserver _o;
  final bool Function() _isInitialized;

  @override
  Component build(BuildContext ctx) {
    ctx.watch<ObservationTime>();
    if (!_isInitialized()) return const Fragment();
    final List<String> ids = _o.live.keys.toList(growable: false);
    final List<Map<String, Object?>> ch = _o
        .recentChanges()
        .map((c) => c.toJson())
        .toList(growable: false);
    if (ids.isEmpty && ch.isEmpty) return const Fragment();
    return Node(
      'riverpod',
      children: <Component>[
        JsonData('invalidatable_providers', ids),
        JsonData('recent_state_changes', ch),
      ],
    );
  }
}
