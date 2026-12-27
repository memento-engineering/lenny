/// The perception-native projection: a [NativeSnapshot] expressed as a
/// genesis_tree `Node`/`Field` tree, mirroring the Flutter core fragment
/// (which carries the semantics record-list as a single `JsonData`).
library;

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';

import 'native_snapshot.dart';

/// Builds the `native` perception fragment from a cached [snapshot].
///
/// The per-node record list is carried as **one** `JsonData('elements', ...)`,
/// NOT a Node-per-element subtree — so the wire shape is flat and sidesteps
/// sibling-name collisions (anonymous Auth0 fields can share empty a11y-ids).
/// This mirrors Flutter's `JsonData('semantics', List<Map>)`.
class NativePerception extends StatelessComponent {
  /// Projects [snapshot] into a measurement tree.
  const NativePerception(this.snapshot, {super.key});

  /// The snapshot being projected.
  final NativeSnapshot snapshot;

  @override
  Component build(BuildContext ctx) => Node(
    'native',
    children: <Component>[
      Field('platform', snapshot.platform),
      Field('node_count', snapshot.nodes.length),
      JsonData('elements', <Map<String, Object?>>[
        for (final NativeNode n in snapshot.nodes) n.toRecord(),
      ]),
    ],
  );
}
