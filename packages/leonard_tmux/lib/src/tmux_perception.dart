/// The perception-native projection: a [TmuxObservation] expressed as a
/// genesis_tree `Node`/`Field` tree, exactly as the Flutter reference
/// extensions (router, dio) project their subsystems — only here the subject
/// is an external tmux server rather than the host app.
library;

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';

import 'tmux_observation.dart';

/// Builds the `tmux` perception fragment from a gathered [observation].
///
/// Session nodes are named by session name, which is unique per server. Pane
/// nodes are named by tmux id (`%0`). tmux lists a pane once for each session
/// that shares its window, so a repeated id becomes one node, from its last
/// row; `pane_count` counts the rows.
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
            for (final s in observation.sessions)
              Node(
                s.name,
                children: <Component>[
                  Field('id', s.id),
                  Field('attached', s.attached),
                  Field('windows', s.windows),
                ],
              ),
          ],
        ),
        Node(
          'panes',
          children: <Component>[
            for (final p in panesById.values)
              Node(
                p.info.id,
                children: <Component>[
                  Field('window', p.info.windowId),
                  Field('command', p.info.currentCommand),
                  Field('pid', p.info.pid),
                  Field('dead', p.info.dead),
                  Field('recent_output', p.recentOutput),
                ],
              ),
          ],
        ),
      ],
    );
  }
}
