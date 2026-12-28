/// The perception-native projection: a [TmuxObservation] expressed as a
/// genesis_tree `Node`/`Field` tree, exactly as the Flutter reference
/// extensions (router, dio) project their subsystems — only here the subject
/// is an external tmux server rather than the host app.
library;

import 'package:genesis_tmux/genesis_tmux.dart';
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:meta/meta.dart';

import 'tmux_observation.dart';

/// Shows the last [TmuxObservation] that is provided above it, and nothing
/// while there is none.
class TmuxView extends StatelessComponent {
  /// Watches the observation, and is built again when another one is provided.
  const TmuxView({super.key});

  @override
  Component build(BuildContext context) {
    final observation = context.watch<TmuxObservation?>();
    return observation == null ? const Fragment() : TmuxPerception(observation);
  }
}

/// Builds the `tmux` perception fragment from a gathered [observation].
///
/// Session nodes are named by session name, which is unique per server. Pane
/// nodes are named by tmux id (`%0`). tmux lists a pane once for each session
/// that shares its window, so a repeated id becomes one node, from its last
/// row; `pane_count` counts the rows.
///
/// A session or a pane that shows the same as in the last [observation] keeps
/// its component, and is not built again.
class TmuxPerception extends StatelessComponent {
  /// Projects [observation] into a measurement tree.
  const TmuxPerception(this.observation, {super.key});

  /// The snapshot being projected.
  final TmuxObservation observation;

  @override
  Component build(BuildContext ctx) {
    final panesById = <String, TmuxPaneSnapshot>{
      for (final p in observation.panes) p.info.id: p,
    };
    return Node(
      'tmux',
      children: <Component>[
        Field('socket', observation.socketLabel),
        Field('session_count', observation.sessions.length),
        Field('pane_count', observation.panes.length),
        Node(
          'sessions',
          children: <Component>[
            Each<_ShownSession>(
              <_ShownSession>[
                for (final s in observation.sessions) _ShownSession(s),
              ],
              keyOf: (shown) => shown.info.name,
              builder: (shown, key) => Node(
                shown.info.name,
                key: key,
                children: <Component>[
                  Field('id', shown.info.id),
                  Field('attached', shown.info.attached),
                  Field('windows', shown.info.windows),
                ],
              ),
            ),
          ],
        ),
        Node(
          'panes',
          children: <Component>[
            Each<_ShownPane>(
              <_ShownPane>[for (final p in panesById.values) _ShownPane(p)],
              keyOf: (shown) => shown.info.id,
              builder: (shown, key) => Node(
                shown.info.id,
                key: key,
                children: <Component>[
                  Field('window', shown.info.windowId),
                  Field('command', shown.info.currentCommand),
                  Field('pid', shown.info.pid),
                  Field('dead', shown.info.dead),
                  Field('recent_output', shown.recentOutput),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A session as the perception shows it: equal to another when all that is
/// shown of the two is equal.
@immutable
final class _ShownSession {
  const _ShownSession(this.info);

  final SessionInfo info;

  @override
  bool operator ==(Object other) =>
      other is _ShownSession &&
      other.info.name == info.name &&
      other.info.id == info.id &&
      other.info.attached == info.attached &&
      other.info.windows == info.windows;

  @override
  int get hashCode =>
      Object.hash(info.name, info.id, info.attached, info.windows);
}

/// A pane as the perception shows it: equal to another when all that is shown
/// of the two is equal. Whether the pane is active, and the exit status of a
/// dead one, are not shown, so neither counts.
@immutable
final class _ShownPane {
  _ShownPane(TmuxPaneSnapshot pane)
    : info = pane.info,
      recentOutput = pane.recentOutput;

  final PaneInfo info;
  final String recentOutput;

  @override
  bool operator ==(Object other) =>
      other is _ShownPane &&
      other.info.id == info.id &&
      other.info.windowId == info.windowId &&
      other.info.currentCommand == info.currentCommand &&
      other.info.pid == info.pid &&
      other.info.dead == info.dead &&
      other.recentOutput == recentOutput;

  @override
  int get hashCode => Object.hash(
    info.id,
    info.windowId,
    info.currentCommand,
    info.pid,
    info.dead,
    recentOutput,
  );
}
