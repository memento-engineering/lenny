library;

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart'
    show
        BuildContext,
        Component,
        Each,
        Fragment,
        Key,
        ProviderBuildContext,
        StatelessComponent;

import 'provider_tracker.dart';

/// Perception-native view of the Riverpod observation fragment.
///
/// It watches the [TrackedProviders] that the extension provides above it. It
/// is built when that state changes and at no other time, so an observation
/// before which no provider changed builds nothing here. Each live provider
/// and each state change is a component of its own with a key, so one that
/// stays is not built again when another comes or goes.
///
/// It shows nothing until the extension is initialized, and nothing while
/// there is neither a live provider nor a change.
///
/// Note: this emits the FULL tree (no in-fragment truncation, no `truncated`
/// key), and the host sends the fragment whole.
/// The agent cuts what is over budget.
class RiverpodPerception extends StatelessComponent {
  /// Shows the [TrackedProviders] provided above it.
  const RiverpodPerception({super.key});

  @override
  Component build(BuildContext context) {
    final TrackedProviders tracked = context.watch<TrackedProviders>();
    if (!tracked.initialized ||
        (tracked.providerIds.isEmpty && tracked.changes.isEmpty)) {
      return const Fragment();
    }
    return Node(
      'riverpod',
      children: <Component>[
        Sequence(
          'invalidatable_providers',
          children: <Component>[
            Each<String>(
              tracked.providerIds,
              keyOf: (String id) => id,
              builder: (String id, Key key) => Field('provider', id, key: key),
            ),
          ],
        ),
        Sequence(
          'recent_state_changes',
          children: <Component>[
            Each<StateChange>(
              tracked.changes,
              keyOf: (StateChange change) => change.number,
              builder: (StateChange change, Key key) => Node(
                'change',
                key: key,
                children: <Component>[
                  Field('provider_id', change.providerId),
                  Field('at_turn', change.atTurn),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
