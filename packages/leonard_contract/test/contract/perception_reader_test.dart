import 'dart:async';
import 'dart:convert';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:leonard_contract/leonard_contract.dart';
import 'package:test/test.dart';

void main() {
  late PerceptionReader reader;

  setUp(() => reader = PerceptionReader());
  tearDown(() => reader.dispose());

  const Node good = Node('good', children: <Component>[Field('ok', true)]);
  const Map<String, Object?> goodFragment = <String, Object?>{'ok': true};

  test('read gives the fragment without the root name', () {
    const Component component = _Wrapped(
      Node(
        'r',
        children: <Component>[
          Field('s', 'a"é'),
          Field('none', null),
          Field('n', 1.5),
          JsonData('list', <Object?>[
            <String, Object?>{
              'id': 1,
              'rect': <Object?>[0, 0.5],
            },
            <Object?>[],
          ]),
          JsonData('map', <String, Object?>{
            'z': 1,
            'a': <String, Object?>{'b': true},
          }),
          Node('group', children: <Component>[Field('ok', true)]),
          Node('empty'),
        ],
      ),
    );

    expect(
      jsonEncode(reader.read(component)),
      r'{"s":"a\"é","none":null,"n":1.5,'
      '"list":[{"id":1,"rect":[0,0.5]},[]],'
      '"map":{"z":1,"a":{"b":true}},'
      '"group":{"ok":true},"empty":{}}',
    );
  });

  test('read gives an empty map for a component that is not a Node', () {
    expect(reader.read(const Field('alone', 1)), <String, Object?>{});
  });

  test('a read that throws leaves the reader usable', () {
    final Component bad = Node(
      'bad',
      children: <Component>[JsonData('at', DateTime(2020))],
    );

    expect(() => reader.read(bad), throwsArgumentError);
    expect(reader.read(good), goodFragment);
  });

  test('two fields of one name throw and leave the reader usable', () {
    const Component bad = Node(
      'bad',
      children: <Component>[Field('a', 1), Field('a', 2)],
    );

    expect(() => reader.read(bad), throwsStateError);
    expect(reader.read(good), goodFragment);
  });

  test(
    'read throws the error of a failed build and leaves the zone alone',
    () async {
      final StateError error = StateError('boom');

      final _Caught caught = await _catch(
        () => reader.read(_FailsInBuild(error)),
      );

      expect(caught.error, same(error));
      expect(caught.uncaught, isEmpty);
    },
  );

  test(
    'project throws the error of a failed build and leaves the reader usable',
    () async {
      final StateError error = StateError('boom');

      final _Caught caught = await _catch(
        () => reader.project(_FailsInBuild(error)),
      );

      expect(caught.error, same(error));
      expect(caught.uncaught, isEmpty);
      expect(reader.project(good).properties.single.name, 'ok');
    },
  );

  test(
    'the error of a failed build keeps the stack trace of that build',
    () async {
      final StateError error = StateError('boom');

      final _Caught caught = await _catch(
        () => reader.read(_FailsInBuild(error)),
      );

      expect(caught.stackTrace.toString(), contains('_FailsInBuild.build'));
    },
  );

  test('an enum reads as its name', () {
    const Component component = Node(
      'r',
      children: <Component>[
        JsonData('map', <String, Object?>{'e': _Mode.slow}),
      ],
    );

    expect(reader.read(component), <String, Object?>{
      'map': <String, Object?>{'e': 'slow'},
    });
  });

  test('nothing stays mounted after a read', () {
    final List<String> log = <String>[];

    reader.read(_Tracked(log));
    expect(log, <String>['init', 'dispose']);

    log.clear();
    reader.project(_Tracked(log));
    expect(log, <String>['init', 'dispose']);
  });

  test('project gives typed properties and nested nodes', () {
    const List<Object?> list = <Object?>[1, 'two'];
    const Map<String, Object?> map = <String, Object?>{'k': 1};
    const DiagnosticsLevel level = DiagnosticsLevel.info;
    const ValueKey<String> key = ValueKey<String>('inner');

    final TreeNode node = reader.project(
      const _Wrapped(
        Node(
          'r',
          children: <Component>[
            Field('s', 'text'),
            Field('i', 3),
            Field('d', 1.5),
            Field('b', true),
            Field('e', _Mode.slow),
            Field('none', null),
            JsonData('list', list),
            JsonData('map', map),
            _Wrapped(
              Node('nested', key: key, children: <Component>[Field('x', 1)]),
            ),
          ],
        ),
      ),
    );

    DiagnosticsProperty object(String name, Object? value) =>
        DiagnosticsProperty.object(
          name: name,
          level: level,
          properties: <DiagnosticsProperty>[
            DiagnosticsProperty.string(
              name: 'value',
              level: level,
              value: value.toString(),
            ),
          ],
        );

    expect(node.componentType, 'Node');
    expect(node.key, isNull);
    expect(node.properties, <DiagnosticsProperty>[
      const DiagnosticsProperty.string(name: 's', level: level, value: 'text'),
      const DiagnosticsProperty.int(name: 'i', level: level, value: 3),
      const DiagnosticsProperty.double(name: 'd', level: level, value: 1.5),
      const DiagnosticsProperty.flag(name: 'b', level: level, value: true),
      const DiagnosticsProperty.enumValue(
        name: 'e',
        level: level,
        value: 'slow',
        enumType: '_Mode',
      ),
      object('none', null),
      object('list', list),
      object('map', map),
    ]);

    final TreeNode nested = node.children.single;
    expect(nested.key, key.toString());
    expect(nested.properties, <DiagnosticsProperty>[
      const DiagnosticsProperty.int(name: 'x', level: level, value: 1),
    ]);

    final Map<String, Object?> json = node.toJson();
    final List<Object?> children = json['children']! as List<Object?>;
    expect(json['seedType'], 'Node');
    expect((children.single! as Map<String, Object?>)['seedType'], 'Node');
  });

  test('project gives a Sequence as a node of its own', () {
    final TreeNode sequence = reader
        .project(
          const Node(
            'r',
            children: <Component>[
              Sequence('steps', children: <Component>[Field('item', 1)]),
            ],
          ),
        )
        .children
        .single;

    expect(sequence.componentType, 'Sequence');
    expect(sequence.properties.single.name, 'item');
  });

  test('project throws ArgumentError when there is no Node', () {
    expect(() => reader.project(const Field('alone', 1)), throwsArgumentError);
    expect(reader.read(good), goodFragment);
  });

  test('ids do not repeat across trees projected by one reader', () {
    const Component component = Node(
      'r',
      children: <Component>[Node('one'), Node('two')],
    );

    final List<String> ids = <String>[
      ..._ids(reader.project(component)),
      ..._ids(reader.project(component)),
    ];

    expect(ids, hasLength(6));
    expect(ids.toSet(), hasLength(6));
  });
}

Iterable<String> _ids(TreeNode node) => <String>[
  node.id,
  for (final TreeNode child in node.children) ..._ids(child),
];

enum _Mode { slow }

class _Wrapped extends StatelessComponent {
  const _Wrapped(this.child);

  final Component child;

  @override
  Component build(BuildContext context) => child;
}

class _Tracked extends StatefulComponent {
  const _Tracked(this.log);

  final List<String> log;

  @override
  State<_Tracked> createState() => _TrackedState();
}

class _TrackedState extends State<_Tracked> {
  @override
  void initState() {
    super.initState();
    component.log.add('init');
  }

  @override
  void dispose() {
    component.log.add('dispose');
    super.dispose();
  }

  @override
  Component build(BuildContext context) => const Node('tracked');
}

class _FailsInBuild extends StatelessComponent {
  const _FailsInBuild(this.error);

  final Error error;

  @override
  Component build(BuildContext context) => throw error;
}

typedef _Caught = ({
  Object? error,
  StackTrace? stackTrace,
  List<Object> uncaught,
});

/// Runs [call] in a zone of its own and gives what it threw, next to the
/// errors that reached the zone instead.
Future<_Caught> _catch(void Function() call) async {
  final List<Object> uncaught = <Object>[];
  Object? error;
  StackTrace? stackTrace;
  runZonedGuarded<void>(() {
    try {
      call();
    } catch (e, s) {
      error = e;
      stackTrace = s;
    }
  }, (Object e, StackTrace _) => uncaught.add(e));
  await pumpEventQueue();
  return (error: error, stackTrace: stackTrace, uncaught: uncaught);
}
