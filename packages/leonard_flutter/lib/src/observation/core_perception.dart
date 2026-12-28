library;

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';

import '../contract/observation_tree.dart';
import '../semantics/semantics_capture.dart';

/// Holds the semantics capture the core perception shows.
///
/// Flutter's semantics tree has to be read, and that read is asynchronous. So
/// the binding captures it for each observation and hands it in here, and the
/// build stays synchronous.
final class CoreSemantics extends StateNotifier<SemanticsSnapshot> {
  /// Starts with the snapshot of an app that shows nothing.
  CoreSemantics() : super(SemanticsSnapshot.empty);

  /// Has the core perception show [snapshot] from the next read on.
  void show(SemanticsSnapshot snapshot) => state = snapshot;
}

/// The perception of the host itself (PRD §9.2): `semantics`, `route_layers`
/// and `errors`, in that order.
///
/// The binding mounts it under the namespace `core` and sends its fragment as
/// `document.core`, like that of every other namespace. What describes one
/// reply and not the app, the stability and the screenshot, is not in it: the
/// binding puts both beside the document.
class CorePerception extends StatelessComponent {
  /// Shows the capture that [semantics] holds, and what [readErrors] gives at
  /// each observation.
  const CorePerception(this.semantics, this.readErrors, {super.key});

  /// Holds the last capture. Its owner disposes it.
  final CoreSemantics semantics;

  /// Reads the errors the host has recorded, as JSON maps.
  final List<Map<String, Object?>> Function() readErrors;

  @override
  Component build(BuildContext context) =>
      StateNotifierProvider<CoreSemantics, SemanticsSnapshot>.value(
        value: semantics,
        child: _CoreFragment(readErrors),
      );
}

class _CoreFragment extends StatelessComponent {
  const _CoreFragment(this.readErrors);

  final List<Map<String, Object?>> Function() readErrors;

  @override
  Component build(BuildContext context) {
    // For the errors, which nothing announces.
    context.watch<ObservationTime>();
    final SemanticsSnapshot snapshot = context.watch<SemanticsSnapshot>();
    return Node(
      'core',
      children: <Component>[
        JsonData('semantics', snapshot.nodes),
        JsonData('route_layers', snapshot.routeLayers),
        JsonData('errors', readErrors()),
      ],
    );
  }
}
