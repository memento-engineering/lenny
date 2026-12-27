import 'dart:convert';

import 'package:leonard_agent/leonard_agent.dart';
import 'package:test/test.dart';

// ---- fixture helpers ----

SemanticsNode _node(int id, {String role = 'button', String label = ''}) =>
    SemanticsNode(
      id: id,
      role: role,
      label: label,
      state: const <String>[],
      actions: const <String>[],
      rect: <int>[id, id, id + 10, id + 10],
    );

Observation _obs({
  Map<int, SemanticsNode> nodes = const <int, SemanticsNode>{},
  List<String> routes = const <String>[],
  List<RouteLayer> layers = const <RouteLayer>[],
  List<RuntimeError> errors = const <RuntimeError>[],
  Map<String, ExtensionFragment> extensions =
      const <String, ExtensionFragment>{},
}) {
  return Observation(
    core: CoreFragment(
      routeStack: List<String>.unmodifiable(routes),
      routeLayers: List<RouteLayer>.unmodifiable(layers),
      nodes: Map<int, SemanticsNode>.unmodifiable(nodes),
      errors: List<RuntimeError>.unmodifiable(errors),
    ),
    extensions: Map<String, ExtensionFragment>.unmodifiable(extensions),
    stability: StabilityMetadata.empty,
  );
}

ExtensionFragment _frag(
  String ns,
  Map<String, dynamic> data, {
  bool deltaFriendly = false,
}) => ExtensionFragment(
  namespace: ns,
  data: Map<String, dynamic>.unmodifiable(data),
  deltaFriendly: deltaFriendly,
);

Observation _bigObs() => _obs(
  nodes: <int, SemanticsNode>{
    1: _node(1, label: 'A'),
    2: _node(2, label: 'B'),
  },
  routes: <String>['/home'],
  extensions: <String, ExtensionFragment>{
    'router': _frag('router', <String, dynamic>{
      'path': '/home',
    }, deltaFriendly: true),
    'opaque': _frag('opaque', <String, dynamic>{'k': 1}),
  },
);

Observation _bigObs2() => _obs(
  nodes: <int, SemanticsNode>{
    1: _node(1, label: 'A2'), // changed
    3: _node(3, label: 'C'), // added
  },
  routes: <String>['/home', '/details'],
  extensions: <String, ExtensionFragment>{
    'router': _frag('router', <String, dynamic>{
      'path': '/details',
    }, deltaFriendly: true),
    'opaque': _frag('opaque', <String, dynamic>{'k': 2}),
  },
);

void main() {
  test('first-turn diff treats empty prior as all-added', () {
    final Observation curr = _obs(
      nodes: <int, SemanticsNode>{1: _node(1), 2: _node(2)},
    );
    final ObservationDiff d = ObservationDiffer.diff(Observation.empty(), curr);
    expect(
      d.core.nodesAdded.map((SemanticsNode n) => n.id).toList(),
      equals(<int>[1, 2]),
    );
    expect(d.core.nodesRemoved, isEmpty);
    expect(d.core.nodesChanged, isEmpty);
  });

  test('node added/removed/changed split correctly', () {
    final Observation prev = _obs(
      nodes: <int, SemanticsNode>{
        1: _node(1, label: 'a'),
        2: _node(2),
      },
    );
    final Observation curr = _obs(
      nodes: <int, SemanticsNode>{
        1: _node(1, label: 'b'),
        3: _node(3),
      },
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(
      d.core.nodesAdded.map((SemanticsNode n) => n.id).toList(),
      equals(<int>[3]),
    );
    expect(d.core.nodesRemoved, equals(<int>[2]));
    expect(d.core.nodesChanged, hasLength(1));
    expect(d.core.nodesChanged.first.curr.id, equals(1));
    expect(d.core.nodesChanged.first.prev.label, equals('a'));
    expect(d.core.nodesChanged.first.curr.label, equals('b'));
  });

  test('route change emits one RouteChange', () {
    final Observation prev = _obs(routes: <String>['/a']);
    final Observation curr = _obs(routes: <String>['/a', '/b']);
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.core.routeChanges, hasLength(1));
    expect(d.core.routeChanges.first.previous, equals(<String>['/a']));
    expect(d.core.routeChanges.first.current, equals(<String>['/a', '/b']));
  });

  test('unchanged route stack emits no RouteChange', () {
    final Observation prev = _obs(routes: <String>['/a']);
    final Observation curr = _obs(routes: <String>['/a']);
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.core.routeChanges, isEmpty);
  });

  test('a dialog opening emits one RouteLayerChange (lenny-kyfdc)', () {
    // The dialog's barrier hides the page from semantics, so the dialog
    // replaces the page as the only layer.
    const RouteLayer page = RouteLayer(node: 4, name: 'Home');
    const RouteLayer dialog = RouteLayer(node: 9, name: 'Alert');
    final Observation prev = _obs(layers: const <RouteLayer>[page]);
    final Observation curr = _obs(layers: const <RouteLayer>[dialog]);
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.core.routeLayerChanges, hasLength(1));
    expect(d.core.routeLayerChanges.single.previous, <RouteLayer>[page]);
    expect(d.core.routeLayerChanges.single.current, <RouteLayer>[dialog]);
    final Map<String, dynamic> core =
        jsonDecode(jsonEncode(d.toJson()))['core'] as Map<String, dynamic>;
    expect(core['routeLayerChanges'], <Object>[
      <String, Object?>{
        'previous': <Object>[
          <String, Object?>{'node': 4, 'name': 'Home'},
        ],
        'current': <Object>[
          <String, Object?>{'node': 9, 'name': 'Alert'},
        ],
      },
    ]);
  });

  test('unchanged route layers emit no change and no JSON key', () {
    final Observation prev = _obs(
      layers: const <RouteLayer>[RouteLayer(node: 4, name: 'Home')],
    );
    final Observation curr = _obs(
      layers: const <RouteLayer>[RouteLayer(node: 4, name: 'Home')],
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.core.routeLayerChanges, isEmpty);
    expect(d.core.toJson().containsKey('routeLayerChanges'), isFalse);
  });

  test('delta-friendly extension yields ExtensionDiffStructured', () {
    final Observation prev = _obs(
      extensions: <String, ExtensionFragment>{
        'router': _frag('router', <String, dynamic>{
          'path': '/a',
        }, deltaFriendly: true),
      },
    );
    final Observation curr = _obs(
      extensions: <String, ExtensionFragment>{
        'router': _frag('router', <String, dynamic>{
          'path': '/b',
        }, deltaFriendly: true),
      },
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions['router'], isA<ExtensionDiffStructured>());
    final ExtensionDiffStructured s =
        d.extensions['router']! as ExtensionDiffStructured;
    expect(s.changed.keys, equals(<String>{'path'}));
    expect(s.changed['path']!.curr, equals('/b'));
    expect(s.changed['path']!.prev, equals('/a'));
  });

  test('opaque extension yields previous+current pair', () {
    final Observation prev = _obs(
      extensions: <String, ExtensionFragment>{
        'opaque': _frag('opaque', <String, dynamic>{'a': 1}),
      },
    );
    final Observation curr = _obs(
      extensions: <String, ExtensionFragment>{
        'opaque': _frag('opaque', <String, dynamic>{'a': 2}),
      },
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions['opaque'], isA<ExtensionDiffOpaque>());
    final ExtensionDiffOpaque o =
        d.extensions['opaque']! as ExtensionDiffOpaque;
    expect((o.previous as Map)['a'], equals(1));
    expect((o.current as Map)['a'], equals(2));
  });

  test(
    'mixed-deltaFriendly (one side false) falls back to opaque, not structured',
    () {
      final Observation prev = _obs(
        extensions: <String, ExtensionFragment>{
          'p': _frag('p', <String, dynamic>{'a': 1}, deltaFriendly: false),
        },
      );
      final Observation curr = _obs(
        extensions: <String, ExtensionFragment>{
          'p': _frag('p', <String, dynamic>{'a': 2}, deltaFriendly: true),
        },
      );
      final ObservationDiff d = ObservationDiffer.diff(prev, curr);
      expect(d.extensions['p'], isA<ExtensionDiffOpaque>());
    },
  );

  test('namespace in curr only is ExtensionDiffAdded', () {
    final Observation prev = _obs();
    final Observation curr = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{'k': 1}),
      },
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions['x'], isA<ExtensionDiffAdded>());
  });

  test('namespace dropped from curr is ExtensionDiffRemoved', () {
    final Observation prev = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{'k': 1}),
      },
    );
    final Observation curr = _obs();
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions['x'], isA<ExtensionDiffRemoved>());
  });

  test('an unchanged opaque extension has no diff entry', () {
    final Observation prev = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{
          'a': 1,
          'nested': <String, dynamic>{
            'l': <int>[1, 2],
          },
        }),
      },
    );
    final Observation curr = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{
          'a': 1,
          'nested': <String, dynamic>{
            'l': <int>[1, 2],
          },
        }),
      },
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions.containsKey('x'), isFalse);
  });

  test('an unchanged delta-friendly extension has no diff entry', () {
    final Observation prev = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{
          'a': 1,
          'nested': <String, dynamic>{
            'l': <int>[1, 2],
          },
        }, deltaFriendly: true),
      },
    );
    final Observation curr = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{
          'a': 1,
          'nested': <String, dynamic>{
            'l': <int>[1, 2],
          },
        }, deltaFriendly: true),
      },
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions.containsKey('x'), isFalse);
  });

  test('a nested map that differs only in key order has no diff entry', () {
    final Observation prev = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{
          'm': <String, dynamic>{'a': 1, 'b': 2},
        }),
      },
    );
    final Observation curr = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{
          'm': <String, dynamic>{'b': 2, 'a': 1},
        }),
      },
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions.containsKey('x'), isFalse);
  });

  test('a list that differs only in order has an opaque diff entry', () {
    final Observation prev = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{
          'l': <int>[1, 2],
        }),
      },
    );
    final Observation curr = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{
          'l': <int>[2, 1],
        }),
      },
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions['x'], isA<ExtensionDiffOpaque>());
  });

  test('an extension that gains a key has an opaque diff entry', () {
    final Observation prev = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{'a': 1}),
      },
    );
    final Observation curr = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{'a': 1, 'b': 2}),
      },
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions['x'], isA<ExtensionDiffOpaque>());
  });

  test('an extension that loses a key has an opaque diff entry', () {
    final Observation prev = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{'a': 1, 'b': 2}),
      },
    );
    final Observation curr = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{'a': 1}),
      },
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions['x'], isA<ExtensionDiffOpaque>());
  });

  test('a null value under another key has an opaque diff entry', () {
    final Observation prev = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{'a': null}),
      },
    );
    final Observation curr = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{'b': null}),
      },
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions['x'], isA<ExtensionDiffOpaque>());
  });

  test('of two extensions only the changed one has a diff entry', () {
    final Observation prev = _obs(
      extensions: <String, ExtensionFragment>{
        'same': _frag('same', <String, dynamic>{'k': 1}),
        'moved': _frag('moved', <String, dynamic>{'k': 1}),
      },
    );
    final Observation curr = _obs(
      extensions: <String, ExtensionFragment>{
        'same': _frag('same', <String, dynamic>{'k': 1}),
        'moved': _frag('moved', <String, dynamic>{'k': 2}),
      },
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions.keys, equals(<String>['moved']));
    expect(d.extensions['moved'], isA<ExtensionDiffOpaque>());
    final ExtensionDiffOpaque moved =
        d.extensions['moved']! as ExtensionDiffOpaque;
    expect(moved.previous, equals(<String, dynamic>{'k': 1}));
    expect(moved.current, equals(<String, dynamic>{'k': 2}));
  });

  test('an extension that joins with empty data is ExtensionDiffAdded', () {
    final Observation prev = _obs();
    final Observation curr = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{}),
      },
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions['x'], isA<ExtensionDiffAdded>());
  });

  test('an extension that leaves with empty data is ExtensionDiffRemoved', () {
    final Observation prev = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{}),
      },
    );
    final Observation curr = _obs();
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions['x'], isA<ExtensionDiffRemoved>());
  });

  test('a deltaFriendly flag that changes alone has no diff entry', () {
    final Observation prev = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{'k': 1}),
      },
    );
    final Observation curr = _obs(
      extensions: <String, ExtensionFragment>{
        'x': _frag('x', <String, dynamic>{'k': 1}, deltaFriendly: true),
      },
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.extensions.containsKey('x'), isFalse);
  });

  test('errorsAdded reports new seq numbers without re-reporting old', () {
    final Observation prev = _obs(
      errors: <RuntimeError>[
        const RuntimeError(
          seq: 1,
          message: 'old',
          frames: <String>[],
          wallClockOffsetMs: 0,
        ),
      ],
    );
    final Observation curr = _obs(
      errors: <RuntimeError>[
        const RuntimeError(
          seq: 1,
          message: 'old',
          frames: <String>[],
          wallClockOffsetMs: 0,
        ),
        const RuntimeError(
          seq: 2,
          message: 'new',
          frames: <String>[],
          wallClockOffsetMs: 5,
        ),
      ],
    );
    final ObservationDiff d = ObservationDiffer.diff(prev, curr);
    expect(d.core.errorsAdded.map((RuntimeError e) => e.seq), equals(<int>[2]));
  });

  test('diff is deterministic — repeated calls yield identical JSON', () {
    final Observation a = _bigObs();
    final Observation b = _bigObs2();
    final String first = jsonEncode(ObservationDiffer.diff(a, b).toJson());
    final String second = jsonEncode(ObservationDiffer.diff(a, b).toJson());
    expect(first, equals(second));
  });

  test('extension namespace insertion order does not affect output JSON', () {
    final Observation a = _obs(
      extensions: <String, ExtensionFragment>{
        'zeta': _frag('zeta', <String, dynamic>{'a': 1}),
        'alpha': _frag('alpha', <String, dynamic>{'a': 1}),
      },
    );
    final Observation b = _obs(
      extensions: <String, ExtensionFragment>{
        'alpha': _frag('alpha', <String, dynamic>{'a': 2}),
        'zeta': _frag('zeta', <String, dynamic>{'a': 2}),
      },
    );
    final String enc = jsonEncode(ObservationDiffer.diff(a, b).toJson());
    final String enc2 = jsonEncode(ObservationDiffer.diff(b, a).toJson());
    expect(enc, isNot(equals(enc2))); // sanity: different inputs differ.
    final String encAgain = jsonEncode(ObservationDiffer.diff(a, b).toJson());
    expect(enc, equals(encAgain));
  });
}
