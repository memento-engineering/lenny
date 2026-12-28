import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:leonard_devtools/src/observation/observation_panel_controller.dart';

const String _unreadable = 'The host sent an observation that cannot be read.';

/// Records each call, and leaves its reply to the test.
class _Host {
  final List<String?> sinces = <String?>[];
  final List<Completer<Map<String, Object?>>> replies =
      <Completer<Map<String, Object?>>>[];

  Future<Map<String, Object?>> load({String? since}) {
    sinces.add(since);
    final Completer<Map<String, Object?>> reply =
        Completer<Map<String, Object?>>();
    replies.add(reply);
    return reply.future;
  }
}

/// A controller whose calls get [replies] in order. A reply that is no map is
/// thrown.
(ObservationPanelController, List<String?>) _scripted(List<Object> replies) {
  final List<String?> sinces = <String?>[];
  final Iterator<Object> next = replies.iterator;
  final ObservationPanelController controller = ObservationPanelController(
    loader: ({String? since}) async {
      sinces.add(since);
      if (!next.moveNext()) throw StateError('one call too many');
      return switch (next.current) {
        final Map<String, Object?> reply => reply,
        final Object error => throw error,
      };
    },
  );
  addTearDown(controller.dispose);
  return (controller, sinces);
}

Map<String, Object?> _whole(Object? revision, Map<String, Object?> document) =>
    <String, Object?>{
      'type': 'Observation',
      'value': <String, Object?>{'revision': revision, 'document': document},
    };

Map<String, Object?> _changed(
  String revision,
  String base,
  List<Object?> changes,
) => <String, Object?>{
  'type': 'Observation',
  'value': <String, Object?>{
    'revision': revision,
    'base': base,
    'changes': changes,
  },
};

Map<String, Object?> _set(String path, Object? value) => <String, Object?>{
  'op': 'replace',
  'path': path,
  'value': value,
};

Map<String, Object?> _count(int count) => <String, Object?>{
  'counter': <String, Object?>{'count': count},
};

/// Two operations, of which the first applies and the second does not.
final List<Object?> _halfFits = <Object?>[
  _set('/counter/count', 9),
  <String, Object?>{'op': 'remove', 'path': '/nobody'},
];

void main() {
  void expectHeld(
    ObservationPanelController controller,
    String? revision,
    Map<String, Object?>? document, {
    String? error,
  }) {
    expect(controller.value.document, document);
    expect(controller.value.revision, revision);
    expect(controller.value.error, error);
    expect(controller.value.isLoading, isFalse);
  }

  test('holds nothing and calls nobody before the first refresh', () {
    final (ObservationPanelController controller, List<String?> sinces) =
        _scripted(<Object>[]);
    expectHeld(controller, null, null);
    expect(sinces, isEmpty);
  });

  test('names no revision at first, and then the one it holds', () async {
    final (
      ObservationPanelController controller,
      List<String?> sinces,
    ) = _scripted(<Object>[
      _whole('k-1', _count(0)),
      _changed('k-2', 'k-1', <Object?>[_set('/counter/count', 1)]),
      _changed('k-3', 'k-2', <Object?>[_set('/counter/count', 2)]),
    ]);

    await controller.refresh();
    expectHeld(controller, 'k-1', _count(0));
    await controller.refresh();
    expectHeld(controller, 'k-2', _count(1));
    await controller.refresh();
    expectHeld(controller, 'k-3', _count(2));

    expect(sinces, <String?>[null, 'k-1', 'k-2']);
  });

  test('empty changes keep the document and the revision', () async {
    final (
      ObservationPanelController controller,
      List<String?> sinces,
    ) = _scripted(<Object>[
      _whole('k-1', _count(0)),
      _changed('k-1', 'k-1', const <Object?>[]),
    ]);

    await controller.refresh();
    await controller.refresh();

    expectHeld(controller, 'k-1', _count(0));
    expect(sinces, <String?>[null, 'k-1']);
  });

  test('takes a whole document in answer to a revision', () async {
    final (ObservationPanelController controller, List<String?> sinces) =
        _scripted(<Object>[_whole('k-1', _count(0)), _whole('m-1', _count(5))]);

    await controller.refresh();
    await controller.refresh();

    expectHeld(controller, 'm-1', _count(5));
    expect(sinces, <String?>[null, 'k-1']);
  });

  test('asks once more for the whole when the base is another', () async {
    final (
      ObservationPanelController controller,
      List<String?> sinces,
    ) = _scripted(<Object>[
      _whole('k-1', _count(0)),
      _changed('k-3', 'k-2', <Object?>[_set('/counter/count', 3)]),
      _whole('k-3', _count(3)),
    ]);

    await controller.refresh();
    await controller.refresh();

    expectHeld(controller, 'k-3', _count(3));
    expect(sinces, <String?>[null, 'k-1', null]);
  });

  test('asks once more for the whole when the patch does not apply', () async {
    final (
      ObservationPanelController controller,
      List<String?> sinces,
    ) = _scripted(<Object>[
      _whole('k-1', _count(0)),
      _changed('k-2', 'k-1', _halfFits),
      _whole('k-2', _count(9)),
    ]);

    await controller.refresh();
    await controller.refresh();

    expectHeld(controller, 'k-2', _count(9));
    expect(sinces, <String?>[null, 'k-1', null]);
  });

  test('a patch that applied in part leaves what is held as it was when the '
      'second call fails', () async {
    final (
      ObservationPanelController controller,
      List<String?> sinces,
    ) = _scripted(<Object>[
      _whole('k-1', _count(0)),
      _changed('k-2', 'k-1', _halfFits),
      StateError('gone'),
      _changed('k-2', 'k-1', <Object?>[_set('/counter/count', 1)]),
    ]);
    await controller.refresh();
    final Map<String, Object?>? held = controller.value.document;

    await controller.refresh();
    expectHeld(controller, 'k-1', _count(0), error: 'Bad state: gone');
    expect(controller.value.document, same(held));

    // The next refresh starts from the same revision.
    await controller.refresh();
    expectHeld(controller, 'k-2', _count(1));
    expect(sinces, <String?>[null, 'k-1', null, 'k-1']);
  });

  test('a call that throws is not followed by another', () async {
    final (ObservationPanelController controller, List<String?> sinces) =
        _scripted(<Object>[_whole('k-1', _count(0)), StateError('gone')]);

    await controller.refresh();
    await controller.refresh();
    await pumpEventQueue();

    expectHeld(controller, 'k-1', _count(0), error: 'Bad state: gone');
    expect(sinces, <String?>[null, 'k-1']);
  });

  test('two replies that cannot be used fail after two calls', () async {
    final (
      ObservationPanelController controller,
      List<String?> sinces,
    ) = _scripted(<Object>[
      _whole('k-1', _count(0)),
      _changed('k-3', 'k-2', const <Object?>[]),
      // Changes answer nobody who named no revision, whatever their base.
      _changed('k-3', 'k-1', const <Object?>[]),
    ]);

    await controller.refresh();
    await controller.refresh();
    await pumpEventQueue();

    expectHeld(controller, 'k-1', _count(0), error: _unreadable);
    expect(sinces, <String?>[null, 'k-1', null]);
  });

  test('a first reply without a value that can be read is asked for once '
      'more', () async {
    for (final Map<String, Object?> reply in <Map<String, Object?>>[
      <String, Object?>{},
      <String, Object?>{'value': 'text'},
      <String, Object?>{'value': <String, Object?>{}},
      <String, Object?>{
        'value': <String, Object?>{'document': 'text'},
      },
      // Neither the base nor the held revision is there to compare.
      <String, Object?>{
        'value': <String, Object?>{'changes': <Object?>[]},
      },
    ]) {
      final (ObservationPanelController controller, List<String?> sinces) =
          _scripted(<Object>[reply, reply]);
      await controller.refresh();
      expectHeld(controller, null, null, error: _unreadable);
      expect(sinces, <String?>[null, null], reason: '$reply');
    }
  });

  test('a revision that is no string is not named', () async {
    final (ObservationPanelController controller, List<String?> sinces) =
        _scripted(<Object>[_whole(7, _count(0)), _whole('k-1', _count(1))]);

    await controller.refresh();
    expectHeld(controller, null, _count(0));
    await controller.refresh();

    expectHeld(controller, 'k-1', _count(1));
    expect(sinces, <String?>[null, null]);
  });

  test('keeps the error while the next refresh loads and clears it when that '
      'succeeds', () async {
    final _Host host = _Host();
    final ObservationPanelController controller = ObservationPanelController(
      loader: host.load,
    );
    addTearDown(controller.dispose);

    final Future<void> first = controller.refresh();
    expect(controller.value.isLoading, isTrue);
    host.replies[0].completeError(StateError('gone'));
    await first;
    expectHeld(controller, null, null, error: 'Bad state: gone');

    final Future<void> second = controller.refresh();
    expect(controller.value.isLoading, isTrue);
    expect(controller.value.error, 'Bad state: gone');
    host.replies[1].complete(_whole('k-1', _count(0)));
    await second;
    expectHeld(controller, 'k-1', _count(0));
  });

  group('an older refresh', () {
    late _Host host;
    late ObservationPanelController controller;
    late Future<void> older;

    setUp(() async {
      host = _Host();
      controller = ObservationPanelController(loader: host.load);
      addTearDown(controller.dispose);
      older = controller.refresh();
      final Future<void> newer = controller.refresh();
      host.replies[1].complete(_whole('k-2', _count(2)));
      await newer;
    });

    test('that succeeds after a newer one changes nothing', () async {
      host.replies[0].complete(_whole('k-1', _count(1)));
      await older;
      expectHeld(controller, 'k-2', _count(2));
    });

    test('that fails after a newer one changes nothing', () async {
      host.replies[0].completeError(StateError('late'));
      await older;
      expectHeld(controller, 'k-2', _count(2));
    });

    test('whose reply cannot be used makes no second call', () async {
      host.replies[0].complete(const <String, Object?>{});
      await older;
      expectHeld(controller, 'k-2', _count(2));
      expect(host.sinces, hasLength(2));
    });
  });

  test('a reply after dispose throws nothing', () async {
    for (final bool succeeds in <bool>[true, false]) {
      final _Host host = _Host();
      final ObservationPanelController controller = ObservationPanelController(
        loader: host.load,
      );
      final Future<void> refresh = controller.refresh();

      controller.dispose();
      if (succeeds) {
        host.replies.single.complete(_whole('k-1', _count(0)));
      } else {
        host.replies.single.completeError(StateError('gone'));
      }

      await expectLater(refresh, completes);
      expect(host.sinces, hasLength(1));
    }
  });
}
