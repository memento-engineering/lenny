import 'package:genesis_tmux/genesis_tmux.dart';
import 'package:leonard_contract/leonard_contract.dart';
import 'package:leonard_tmux/leonard_tmux.dart';
import 'package:test/test.dart';

TmuxPaneSnapshot _pane(String id, String recentOutput) => TmuxPaneSnapshot(
  info: PaneInfo(
    id: id,
    windowId: '@0',
    pid: 1234,
    active: true,
    dead: false,
    deadStatus: null,
    currentCommand: 'bash',
  ),
  recentOutput: recentOutput,
);

Map<String, Object?> _paneFragment(String recentOutput) => <String, Object?>{
  'window': '@0',
  'command': 'bash',
  'pid': 1234,
  'dead': false,
  'recent_output': recentOutput,
};

void main() {
  // tmux lists the panes of a window shared by two sessions once for each.
  test('a pane listed twice is sent once, as its last row', () {
    final tree = ObservationTree(
      sources: {
        'tmux': () => TmuxPerception(
          TmuxObservation(
            socketLabel: '-L s',
            sessions: const <SessionInfo>[],
            panes: <TmuxPaneSnapshot>[
              _pane('%0', 'first'),
              _pane('%1', 'other'),
              _pane('%0', 'last'),
            ],
          ),
        ),
      },
      log: printOnFailure,
    );
    addTearDown(tree.dispose);

    expect(tree.read()['tmux'], <String, Object?>{
      'socket': '-L s',
      'session_count': 0,
      'pane_count': 3,
      'sessions': <String, Object?>{},
      'panes': <String, Object?>{
        '%0': _paneFragment('last'),
        '%1': _paneFragment('other'),
      },
    });
  });
}
