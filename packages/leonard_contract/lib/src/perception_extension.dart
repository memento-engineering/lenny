library;

import 'package:genesis_tree/genesis_tree.dart' show Component;

import 'extension.dart';

/// Marks a [LeonardExtension] as the sole observation surface for its
/// namespace. The host shows an `extensions.<namespace>` fragment for each
/// registered extension that mixes this in; one that does not mix it in
/// contributes no fragment.
///
/// Three rules hold for what [buildPerception] returns:
///
/// * It is built once and stays mounted. The host calls [buildPerception] one
///   time, after `initialize`, and reads the mounted component at each
///   observation. So state is read in a component's `build`, and never in
///   [buildPerception] itself, where it would be read once for good.
/// * An extension with nothing to show builds `const Fragment()`. Its namespace
///   is then left out of the observation, and is back as soon as the component
///   builds something again.
/// * A value that depends on the moment of the read comes from
///   `context.watch<ObservationTime>()`, and a component that watches it is
///   built once for each observation. A component that reads plain state, which
///   tells nobody when it changes, watches it too.
///
/// A build only reads. It never waits and never does I/O: whatever watches the
/// source keeps the state current, and `initialize` starts it.
mixin PerceptionExtension on LeonardExtension {
  /// The component whose data is this extension's fragment. Called once.
  Component buildPerception();
}
