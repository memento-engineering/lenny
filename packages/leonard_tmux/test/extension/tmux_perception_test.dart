import 'package:genesis_tmux/genesis_tmux.dart';
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:leonard_contract/leonard_contract.dart';
import 'package:leonard_tmux/src/tmux_observation.dart';
import 'package:leonard_tmux/src/tmux_perception.dart';
import 'package:test/test.dart';

TmuxPaneSnapshot _pane(
  String id,
  String recentOutput, {
  String windowId = '@0',
  String currentCommand = 'bash',
  int pid = 1234,
  bool dead = false,
  bool active = true,
}) => TmuxPaneSnapshot(
  info: PaneInfo(
    id: id,
    windowId: windowId,
    pid: pid,
    active: active,
    dead: dead,
    deadStatus: null,
    currentCommand: currentCommand,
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

SessionInfo _session(
  String id,
  String name, {
  bool attached = false,
  int windows = 1,
}) => SessionInfo(id: id, name: name, attached: attached, windows: windows);

/// The sessions `a` and `b` and the panes `%0` and `%1`, new at each call.
TmuxObservation _observation({
  List<SessionInfo>? sessions,
  List<TmuxPaneSnapshot>? panes,
}) => TmuxObservation(
  socketLabel: '-L s',
  sessions: sessions ?? [_session(r'$0', 'a'), _session(r'$1', 'b')],
  panes: panes ?? [_pane('%0', 'zero'), _pane('%1', 'one')],
);

/// An element, and the component it held at one moment.
typedef _Mounted = ({Element element, Component component});

/// A [TmuxView] mounted in a document of its own, beneath the clock of a host.
final class _MountedView {
  _MountedView() {
    binding.attachRoot(
      StateNotifierProvider<ObservationClock, ObservationTime>.value(
        value: clock,
        child:
            StateNotifierProvider<
              TmuxObservationNotifier,
              TmuxObservation?
            >.value(
              value: notifier,
              child: Document(painter: painter, child: const TmuxView()),
            ),
      ),
    );
    addTearDown(binding.dispose);
  }

  final ObservationClock clock = ObservationClock(DateTime.now);
  final TmuxObservationNotifier notifier = TmuxObservationNotifier();
  final ChangePainter painter = ChangePainter();
  final TreeBinding binding = TreeBinding();

  /// Makes one observation as a host does, and gives what changed in it.
  List<DataChange> observe() {
    clock.tick();
    binding.pump();
    return painter.take().entries;
  }

  /// What is mounted for the [TmuxPerception].
  _Mounted get perception =>
      _mounted.singleWhere((m) => m.component is TmuxPerception);

  /// What is mounted for each session and each pane, by its name.
  Map<String, _Mounted> get nodes => {
    for (final mounted in _mounted)
      if (mounted.component case Node(:final name, key: _?)) name: mounted,
  };

  List<_Mounted> get _mounted {
    final found = <_Mounted>[];
    void visit(Element element) {
      found.add((element: element, component: element.component));
      element.visitChildren(visit);
    }

    visit(binding.rootElement!);
    return found;
  }
}

/// Expects that nothing was built again for [before]: [after] is the same
/// element, and holds the same component.
void _expectKept(_Mounted after, _Mounted before) {
  expect(after.element, same(before.element));
  expect(after.component, same(before.component));
}

/// Expects that [after] is the element of [before], built again.
void _expectBuiltAgain(_Mounted after, _Mounted before) {
  expect(after.element, same(before.element));
  expect(after.component, isNot(same(before.component)));
}

/// Shows [_observation] and then [next], and expects that this changes the one
/// value beneath [parentPointer], and builds the session or the pane [name]
/// again and no other.
void _expectOneBuiltAgain(
  TmuxObservation next, {
  required String name,
  required String parentPointer,
  required Object previousValue,
  required Object value,
}) {
  final view = _MountedView();
  view.notifier.show(_observation());
  view.observe();
  final before = view.nodes;

  view.notifier.show(next);
  expect(view.observe(), [
    isA<DataValueChanged>()
        .having((c) => c.parentPointer, 'parentPointer', parentPointer)
        .having((c) => c.previousValue, 'previousValue', previousValue)
        .having((c) => c.value, 'value', value),
  ]);
  final after = view.nodes;
  expect(after.keys, before.keys);
  for (final MapEntry(:key, value: mounted) in before.entries) {
    if (key == name) {
      _expectBuiltAgain(after[key]!, mounted);
    } else {
      _expectKept(after[key]!, mounted);
    }
  }
}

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

  group('TmuxView', () {
    test('an observation with no refresh before it builds nothing again', () {
      final view = _MountedView();
      expect(view.observe(), isEmpty);

      view.notifier.show(_observation());
      expect(view.observe(), [isA<DataInserted>()]);
      final perception = view.perception;
      final nodes = view.nodes;
      expect(nodes.keys, ['a', 'b', '%0', '%1']);

      expect(view.observe(), isEmpty);
      _expectKept(view.perception, perception);
      final after = view.nodes;
      expect(after.keys, nodes.keys);
      for (final name in nodes.keys) {
        _expectKept(after[name]!, nodes[name]!);
      }
    });

    test('a refresh that changed the output of one pane builds that pane '
        'alone again', () {
      final view = _MountedView();
      view.notifier.show(_observation());
      view.observe();
      final perception = view.perception;
      final nodes = view.nodes;

      view.notifier.show(
        _observation(panes: [_pane('%0', 'zero'), _pane('%1', 'changed')]),
      );
      expect(view.observe(), [
        isA<DataValueChanged>()
            .having((c) => c.parentPointer, 'parentPointer', '/tmux/panes/%1')
            .having((c) => c.previousValue, 'previousValue', 'one')
            .having((c) => c.value, 'value', 'changed'),
      ]);
      // The view was built again: each build of it makes a new perception.
      _expectBuiltAgain(view.perception, perception);
      final after = view.nodes;
      _expectBuiltAgain(after['%1']!, nodes['%1']!);
      for (final name in ['a', 'b', '%0']) {
        _expectKept(after[name]!, nodes[name]!);
      }
    });

    // One member at a time, so that each is seen to count on its own.
    for (final (member, session, previous, value) in [
      // A session closed and opened again under its name has another id.
      ('id', _session(r'$9', 'a'), r'$0', r'$9'),
      ('attached', _session(r'$0', 'a', attached: true), false, true),
      ('windows', _session(r'$0', 'a', windows: 2), 1, 2),
    ]) {
      test('a refresh that changed the $member of one session builds that '
          'session alone again', () {
        _expectOneBuiltAgain(
          _observation(sessions: [session, _session(r'$1', 'b')]),
          name: 'a',
          parentPointer: '/tmux/sessions/a',
          previousValue: previous,
          value: value,
        );
      });
    }

    for (final (member, pane, previous, value) in [
      ('window', _pane('%1', 'one', windowId: '@7'), '@0', '@7'),
      ('command', _pane('%1', 'one', currentCommand: 'vim'), 'bash', 'vim'),
      ('pid', _pane('%1', 'one', pid: 4321), 1234, 4321),
      ('dead', _pane('%1', 'one', dead: true), false, true),
    ]) {
      test('a refresh that changed the $member of one pane builds that pane '
          'alone again', () {
        _expectOneBuiltAgain(
          _observation(panes: [_pane('%0', 'zero'), pane]),
          name: '%1',
          parentPointer: '/tmux/panes/%1',
          previousValue: previous,
          value: value,
        );
      });
    }

    test('a refresh equal to the last builds no session and no pane again', () {
      final view = _MountedView();
      view.notifier.show(_observation());
      view.observe();
      final perception = view.perception;
      final nodes = view.nodes;
      expect(nodes, hasLength(4));

      // Which pane is active is not shown.
      view.notifier.show(
        _observation(
          panes: [_pane('%0', 'zero'), _pane('%1', 'one', active: false)],
        ),
      );
      expect(view.observe(), isEmpty);
      _expectBuiltAgain(view.perception, perception);
      final after = view.nodes;
      expect(after.keys, nodes.keys);
      for (final name in nodes.keys) {
        _expectKept(after[name]!, nodes[name]!);
      }
    });

    test('a new pane is one insertion and a closed session is one removal', () {
      final view = _MountedView();
      view.notifier.show(_observation());
      view.observe();

      List<TmuxPaneSnapshot> threePanes() => [
        _pane('%0', 'zero'),
        _pane('%1', 'one'),
        _pane('%2', 'two'),
      ];
      // The count comes first each time, because it stands before the lists.
      view.notifier.show(_observation(panes: threePanes()));
      expect(view.observe(), [
        isA<DataValueChanged>()
            .having((c) => c.parentPointer, 'parentPointer', '/tmux')
            .having((c) => c.previousValue, 'previousValue', 2)
            .having((c) => c.value, 'value', 3),
        isA<DataInserted>()
            .having((c) => c.parentPointer, 'parentPointer', '/tmux/panes')
            .having((c) => c.datum.name, 'datum.name', '%2'),
      ]);

      view.notifier.show(
        _observation(sessions: [_session(r'$1', 'b')], panes: threePanes()),
      );
      expect(view.observe(), [
        isA<DataValueChanged>()
            .having((c) => c.parentPointer, 'parentPointer', '/tmux')
            .having((c) => c.previousValue, 'previousValue', 2)
            .having((c) => c.value, 'value', 1),
        isA<DataRemoved>()
            .having((c) => c.parentPointer, 'parentPointer', '/tmux/sessions')
            .having((c) => c.datum.name, 'datum.name', 'a'),
      ]);
    });
  });
}
