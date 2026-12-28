/// The perception-native projection: the last [NativeSnapshot] expressed as a
/// genesis_tree `Node`/`Field` tree, with one component for each element of the
/// screen, so that an element that did not change is not built again.
library;

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';

import 'native_snapshot.dart';

/// Builds the `native` perception fragment from the snapshot that the provider
/// above it holds.
///
/// It watches a `NativeSnapshot?`, so it needs a `StateNotifierProvider` of one
/// above it, as `NativeExtension.buildPerception()` gives. It shows nothing
/// without one, and nothing while the snapshot is null.
///
/// The elements are a list, in which each has a component of its own that is
/// known by [NativeNode.id]. An element that is equal to the one with its id in
/// the last snapshot keeps its component and is not built. No two elements share
/// an id, while accessibility ids can be empty or repeated.
class NativePerception extends StatelessComponent {
  /// Shows the snapshot of the provider above it.
  const NativePerception({super.key});

  @override
  Component build(BuildContext context) {
    final NativeSnapshot? snapshot = context.watch<NativeSnapshot?>();
    if (snapshot == null) return const Fragment();
    return Node(
      'native',
      children: <Component>[
        Field('platform', snapshot.platform),
        Field('node_count', snapshot.nodes.length),
        Sequence(
          'elements',
          children: <Component>[
            Each<NativeNode>(
              snapshot.nodes,
              keyOf: (NativeNode node) => node.id,
              builder: (NativeNode node, Key key) =>
                  _NativeElement(node, key: key),
            ),
          ],
        ),
      ],
    );
  }
}

/// Shows one element, with the members its record has and in their order.
class _NativeElement extends StatelessComponent {
  const _NativeElement(this.node, {super.key});

  final NativeNode node;

  // Each member is keyed by its name, so that one that appears is put in and
  // does not rename those after it.
  @override
  Component build(BuildContext context) => Node(
    'element',
    children: <Component>[
      for (final MapEntry<String, Object?>(key: name, :value)
          in node.toRecord().entries)
        if (value is List || value is Map)
          JsonData(name, value, key: ValueKey<String>(name))
        else
          Field(name, value, key: ValueKey<String>(name)),
    ],
  );
}
