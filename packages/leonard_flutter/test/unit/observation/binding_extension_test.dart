import 'dart:convert';
import 'dart:developer' as developer;

import 'package:leonard_flutter/contract.dart';
import 'package:leonard_flutter/leonard_flutter.dart';
import 'package:leonard_flutter/src/observation/budgeted_json.dart'
    show kCoreBudgetBytes;
import 'package:flutter/foundation.dart' hide DiagnosticsProperty;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genesis_tree/data.dart' as genesis;
import 'package:genesis_tree/genesis_tree.dart' as genesis;

const String _ext = 'ext.leonard.core.get_stable_observation';
const String _diagExt = 'ext.leonard.core.get_diagnostics_tree';

class _ExtensionA extends LeonardExtension with PerceptionExtension {
  int buildPerceptionCalls = 0;

  @override
  String get namespace => 'a';
  @override
  List<LeonardTool> get tools => const <LeonardTool>[];
  @override
  Future<void> initialize(ExtensionContext ctx) async {}
  @override
  genesis.Component buildPerception() {
    buildPerceptionCalls++;
    return const genesis.Node(
      'a',
      children: <genesis.Component>[genesis.Field('extensionA', true)],
    );
  }

  @override
  Future<BusyState> busyState() async => BusyState.idle;
  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}
  @override
  Future<void> dispose() async {}
}

class _ExtensionB extends LeonardExtension with PerceptionExtension {
  const _ExtensionB();
  @override
  String get namespace => 'b';
  @override
  List<LeonardTool> get tools => const <LeonardTool>[];
  @override
  Future<void> initialize(ExtensionContext ctx) async {}
  @override
  genesis.Component buildPerception() => genesis.Node(
    'b',
    children: <genesis.Component>[genesis.Field('extensionB', 1)],
  );
  @override
  Future<BusyState> busyState() async => BusyState.idle;
  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}
  @override
  Future<void> dispose() async {}
}

/// Perception extension that has nothing to show — its fragment/subtree must
/// be OMITTED from both observation and diagnostics.
class _IdleExtension extends LeonardExtension with PerceptionExtension {
  const _IdleExtension();
  @override
  String get namespace => 'idle_ext';
  @override
  List<LeonardTool> get tools => const <LeonardTool>[];
  @override
  Future<void> initialize(ExtensionContext ctx) async {}
  @override
  genesis.Component buildPerception() => const genesis.Fragment();
  @override
  Future<BusyState> busyState() async => BusyState.idle;
  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}
  @override
  Future<void> dispose() async {}
}

/// Perception extension whose buildPerception throws — the binding must
/// ISOLATE the failure (no subtree, call still succeeds).
class _ThrowingExtension extends LeonardExtension with PerceptionExtension {
  const _ThrowingExtension();
  @override
  String get namespace => 'throwing';
  @override
  List<LeonardTool> get tools => const <LeonardTool>[];
  @override
  Future<void> initialize(ExtensionContext ctx) async {}
  @override
  genesis.Component buildPerception() =>
      throw StateError('boom in diagnostics build');
  @override
  Future<BusyState> busyState() async => BusyState.idle;
  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}
  @override
  Future<void> dispose() async {}
}

/// Perception extension with a chunky payload — small enough to fit the
/// default diagnostics budget, big enough that a lowered test budget
/// drops subtrees from the tail.
class _OversizedExtension extends LeonardExtension with PerceptionExtension {
  const _OversizedExtension();
  @override
  String get namespace => 'oversized';
  @override
  List<LeonardTool> get tools => const <LeonardTool>[];
  @override
  Future<void> initialize(ExtensionContext ctx) async {}
  @override
  genesis.Component buildPerception() => genesis.Node(
    'oversized',
    children: <genesis.Component>[genesis.Field('payload', 'x' * 400)],
  );
  @override
  Future<BusyState> busyState() async => BusyState.idle;
  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}
  @override
  Future<void> dispose() async {}
}

/// Shows what a test gives it, and nothing before that.
class _GivenExtension extends LeonardExtension with PerceptionExtension {
  _GivenExtension(this.namespace);

  /// Gives what is shown, or throws. Null for nothing.
  genesis.Component Function()? show;

  @override
  final String namespace;
  @override
  List<LeonardTool> get tools => const <LeonardTool>[];
  @override
  Future<void> initialize(ExtensionContext ctx) async {}
  @override
  genesis.Component buildPerception() => RouterView(() => show?.call());
  @override
  Future<BusyState> busyState() async => BusyState.idle;
  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}
  @override
  Future<void> dispose() async {}
}

/// The component of a [_GivenExtension]. An error in it names this class.
class RouterView extends genesis.StatelessComponent {
  const RouterView(this.shown);

  final genesis.Component? Function() shown;

  @override
  genesis.Component build(genesis.BuildContext context) {
    context.watch<ObservationTime>();
    return shown() ?? const genesis.Fragment();
  }
}

/// Applies [patch], a JSON Patch, to a copy of [document]. Throws when an
/// operation is unknown or names nothing.
Object? _applied(Object? document, Object? patch) {
  final Map<String, Object?> holder = <String, Object?>{
    '': jsonDecode(jsonEncode(document)),
  };

  (Object?, String) find(Object? pointer) {
    final List<String> tokens = <String>[
      for (final String token in (pointer! as String).split('/'))
        token.replaceAll('~1', '/').replaceAll('~0', '~'),
    ];
    Object? parent = holder;
    for (final String token in tokens.take(tokens.length - 1)) {
      parent = parent is List<Object?>
          ? parent[int.parse(token)]
          : (parent! as Map<String, Object?>)[token];
    }
    return (parent, tokens.last);
  }

  void add(Object? pointer, Object? value) {
    final (Object? parent, String token) = find(pointer);
    if (parent is List<Object?>) {
      parent.insert(int.parse(token), value);
    } else {
      (parent! as Map<String, Object?>)[token] = value;
    }
  }

  Object? remove(Object? pointer) {
    final (Object? parent, String token) = find(pointer);
    if (parent is List<Object?>) return parent.removeAt(int.parse(token));
    final Map<String, Object?> map = parent! as Map<String, Object?>;
    if (!map.containsKey(token)) throw StateError('$pointer names nothing');
    return map.remove(token);
  }

  for (final Object? operation in jsonDecode(jsonEncode(patch)) as List) {
    final Map<String, Object?> members = operation! as Map<String, Object?>;
    final Object? path = members['path'];
    switch (members['op']) {
      case 'add':
        add(path, members['value']);
      case 'remove':
        remove(path);
      case 'replace':
        remove(path);
        add(path, members['value']);
      case 'move':
        add(path, remove(members['from']));
      case final Object? other:
        throw StateError('unknown operation $other');
    }
  }
  return holder[''];
}

/// A screen of [count] labelled semantics records, all inside the 800 by 600
/// test view.
class _RecordScreen extends StatelessWidget {
  const _RecordScreen();

  static const int count = 300;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      children: <Widget>[
        for (int i = 0; i < count; i++)
          Positioned(
            left: (i ~/ 100) * 40,
            top: (i % 100) * 5,
            width: 30,
            height: 4,
            child: Semantics(container: true, label: 'record $i ${'x' * 100}'),
          ),
      ],
    ),
  );
}

/// Every property name reachable in [node]'s subtree (top-level property
/// names only — nested object properties keep their carrier's name).
Set<String> _propertyNames(genesis.TreeNode node) => <String>{
  for (final genesis.DiagnosticsProperty p in node.properties) p.name,
  for (final genesis.TreeNode c in node.children) ..._propertyNames(c),
};

/// The id of every node in [node]'s subtree, [node] included.
List<String> _nodeIds(genesis.TreeNode node) => <String>[
  node.id,
  for (final genesis.TreeNode c in node.children) ..._nodeIds(c),
];

void main() {
  // Plain test() (not testWidgets) — once a Flutter binding is installed
  // in a process it cannot be torn down (PRD §6.5), so all assertions
  // share one binding via setUpAll.
  late LeonardBinding binding;
  final _ExtensionA extensionA = _ExtensionA();
  final _GivenExtension router = _GivenExtension('router');
  final _GivenExtension dio = _GivenExtension('dio');
  // Scripted clock for the policy loop's `nowMs` so a one-iteration
  // `budget` termination is deterministic. First call returns 0,
  // subsequent calls return values past the action-relative budget.
  final List<int> clockTicks = <int>[0, 100, 100, 100];
  int clockIdx = 0;
  int now() =>
      clockTicks[clockIdx < clockTicks.length
          ? clockIdx++
          : clockTicks.length - 1];

  setUpAll(() {
    binding = LeonardBinding.ensureInitialized(
      extensions: <LeonardExtension>[
        extensionA,
        const _ExtensionB(),
        const _IdleExtension(),
        const _ThrowingExtension(),
        const _OversizedExtension(),
        router,
        dio,
      ],
    )!;
    binding.debugSetPolicyLoopSeamsForTesting(
      waitForFrame: () async {},
      nowMs: now,
    );
  });

  setUp(() {
    clockIdx = 0;
  });

  group('Registration', () {
    test('extension is registered exactly once in debug mode', () {
      if (kReleaseMode) {
        expect(binding.debugHasRegisteredExtension(_ext), isFalse);
        return;
      }
      if (kProfileMode) {
        // AC: kDebugMode-gated; profile-only builds must NOT register.
        expect(binding.debugHasRegisteredExtension(_ext), isFalse);
        return;
      }
      expect(binding.debugHasRegisteredExtension(_ext), isTrue);
      // Re-registering throws -> name was already taken via our path.
      expect(
        () => developer.registerExtension(
          _ext,
          (String m, Map<String, String> p) async =>
              developer.ServiceExtensionResponse.result('{}'),
        ),
        throwsArgumentError,
      );
    });
  });

  // The framework registers persistent frame callbacks at boot, so
  // `frameworkBusySnapshot().isAnyBusy` is true under tests. Drive the
  // loop with a tiny action-relative budget so it terminates on
  // `budget` rather than waiting for an idle frame that never comes.
  Map<String, String> params() => <String, String>{
    'actionRelativeBudgetMs': '1',
  };

  const Map<String, Object?> throwingFragment = <String, Object?>{
    'error': <String, Object?>{
      'message': 'Bad state: boom in diagnostics build',
      'context': 'building the perception of throwing',
    },
  };

  // The document of the reply [obs]: the core first, then registration order,
  // with the idle extension left out and the throwing one as an error.
  void expectWholeDocument(Map<String, Object?> obs) {
    final Map<String, Object?> document =
        obs['document']! as Map<String, Object?>;
    expect(document.keys, <String>['core', 'a', 'b', 'throwing', 'oversized']);
    expect((document['core']! as Map<String, Object?>).keys, <String>[
      'semantics',
      'route_layers',
      'errors',
    ]);
    expect(document['a'], <String, Object?>{'extensionA': true});
    expect(document['b'], <String, Object?>{'extensionB': 1});
    expect(document['throwing'], throwingFragment);
  }

  void mount(Widget screen) {
    binding.attachRootWidget(binding.wrapWithDefaultView(screen));
    binding.handleBeginFrame(Duration.zero);
    binding.handleDrawFrame();
  }

  group('MergedShape', () {
    test('a reply holds one document and the stability', () async {
      if (!kDebugMode) return;
      final String body = await binding.invokeServiceExtension(_ext, params());
      final Map<String, Object?> outer =
          jsonDecode(body) as Map<String, Object?>;
      expect(outer['type'], 'Observation');
      final Map<String, Object?> obs = outer['value']! as Map<String, Object?>;
      expect(obs.keys, <String>['revision', 'document', 'stability']);
      expectWholeDocument(obs);
      final Map<String, Object?> stability =
          obs['stability']! as Map<String, Object?>;
      expect(stability['policy'], 'action-relative');
      // Either idle or budget — either is a valid first-iteration termination.
      expect(<String>['idle', 'budget'], contains(stability['terminated_by']));
      expect(stability['framework_busy'], isMap);
      expect(stability['extensions_busy'], isList);
    });

    test('a core over 32768 bytes arrives whole with every semantics '
        'record', () async {
      if (!kDebugMode) return;
      final SemanticsHandle handle = binding.ensureSemantics();
      try {
        mount(const _RecordScreen());
        final String body = await binding.invokeServiceExtension(
          _ext,
          params(),
        );
        final Map<String, Object?> obs =
            (jsonDecode(body) as Map<String, Object?>)['value']!
                as Map<String, Object?>;

        // The screen mounted, and its core is over the old budget.
        final Map<String, Object?> core =
            (obs['document']! as Map<String, Object?>)['core']!
                as Map<String, Object?>;
        final List<Object?> semantics = core['semantics']! as List<Object?>;
        expect(
          semantics.where(
            (Object? r) => '${(r! as Map<String, Object?>)['label']}'
                .startsWith('record '),
          ),
          hasLength(_RecordScreen.count),
        );
        expect(
          utf8
              .encode(
                jsonEncode(<String, Object?>{
                  ...core,
                  'stability': obs['stability'],
                }),
              )
              .length,
          greaterThan(kCoreBudgetBytes),
        );

        final Map<String, Object?> live =
            jsonDecode(
                  await binding.invokeServiceExtension(
                    'ext.leonard.core.get_semantics',
                    const <String, String>{},
                  ),
                )
                as Map<String, Object?>;
        expect(semantics, live['semantics']);
        for (final String mark in <String>[
          '_truncated',
          'originalBytes',
          'budgetBytes',
          'droppedNodes',
        ]) {
          expect(obs, isNot(contains(mark)));
          expect(core, isNot(contains(mark)));
        }
      } finally {
        // Leave a small tree to the tests that follow.
        mount(const SizedBox.shrink());
        handle.dispose();
      }
    });
  });

  group('KeptTree', () {
    test('a failed extension is sent as an error in its place', () async {
      if (!kDebugMode) return;
      for (int i = 0; i < 2; i++) {
        final String body = await binding.invokeServiceExtension(
          _ext,
          params(),
        );
        final Map<String, Object?> document =
            ((jsonDecode(body) as Map<String, Object?>)['value']!
                    as Map<String, Object?>)['document']!
                as Map<String, Object?>;
        expect(document['throwing'], throwingFragment);
        expect(document.keys.toList().indexOf('throwing'), 3);
      }
    });

    test('ten observations build each perception once', () async {
      if (!kDebugMode) return;
      for (int i = 0; i < 10; i++) {
        final String body = await binding.invokeServiceExtension(
          _ext,
          params(),
        );
        final Map<String, Object?> obs =
            (jsonDecode(body) as Map<String, Object?>)['value']!
                as Map<String, Object?>;
        expect(
          (obs['document']! as Map<String, Object?>)['a'],
          <String, Object?>{'extensionA': true},
        );
      }

      expect(extensionA.buildPerceptionCalls, 1);
    });

    test('a reply holds one document, the stability and the screenshot when '
        'asked for', () async {
      if (!kDebugMode) return;
      binding.debugSetScreenshotCaptureForTesting(() async => 'AAAA');
      addTearDown(() => binding.debugSetScreenshotCaptureForTesting(null));

      final String body = await binding.invokeServiceExtension(
        _ext,
        <String, String>{...params(), 'includeScreenshot': 'true'},
      );
      final Map<String, Object?> obs =
          (jsonDecode(body) as Map<String, Object?>)['value']!
              as Map<String, Object?>;
      expect(obs.keys, <String>[
        'revision',
        'document',
        'stability',
        'screenshot_png_b64',
      ]);
      expectWholeDocument(obs);
      expect(obs['screenshot_png_b64'], 'AAAA');
    });

    test('a screenshot that cannot be taken is left out', () async {
      if (!kDebugMode) return;
      binding.debugSetScreenshotCaptureForTesting(() async => null);
      addTearDown(() => binding.debugSetScreenshotCaptureForTesting(null));

      final String body = await binding.invokeServiceExtension(
        _ext,
        <String, String>{...params(), 'includeScreenshot': 'true'},
      );

      expect(
        ((jsonDecode(body) as Map<String, Object?>)['value']!
                as Map<String, Object?>)
            .keys,
        isNot(contains('screenshot_png_b64')),
      );
    });

    test('two diagnostics replies read one mounted tree', () async {
      if (!kDebugMode) return;
      Future<List<String>> childIds() async {
        final Map<String, Object?> out =
            jsonDecode(
                  await binding.invokeServiceExtension(
                    _diagExt,
                    const <String, String>{},
                  ),
                )
                as Map<String, Object?>;
        final genesis.TreeSnapshot snap = genesis.TreeSnapshot.fromJson(
          (out['diagnostics_tree']! as Map).cast<String, Object?>(),
        );
        return <String>[
          for (final genesis.TreeNode child in snap.root.children) child.id,
        ];
      }

      final List<String> first = await childIds();
      final List<String> second = await childIds();

      // Core, a, b and oversized.
      expect(first, hasLength(4));
      expect(second, first);
      expect(extensionA.buildPerceptionCalls, 1);
    });
  });

  group('a reply that names its revision', () {
    Future<Map<String, Object?>> observe([
      Map<String, String> more = const <String, String>{},
    ]) async =>
        (jsonDecode(
                  await binding.invokeServiceExtension(_ext, <String, String>{
                    ...params(),
                    ...more,
                  }),
                )
                as Map<String, Object?>)['value']!
            as Map<String, Object?>;

    void resetScreen() {
      binding.debugSetSemanticsCaptureForTesting(null);
      router.show = null;
      dio.show = null;
    }

    genesis.Component route() => const genesis.Node(
      'router',
      children: <genesis.Component>[
        genesis.Field('current_route_name', '/'),
        genesis.Field('arguments', null),
      ],
    );

    test('is one of the four of the design', () async {
      if (!kDebugMode) return;
      addTearDown(resetScreen);

      const Map<String, Object> add = <String, Object>{
        'id': 1,
        'role': 'button',
        'rect': <int>[0, 0, 80, 48],
        'label': 'Add',
        'actions': <String>['tap'],
      };
      Map<String, Object> count(String label) => <String, Object>{
        'id': 2,
        'role': 'text',
        'rect': <int>[0, 48, 80, 72],
        'label': label,
      };
      const Map<String, Object> milk = <String, Object>{
        'id': 3,
        'role': 'text',
        'rect': <int>[0, 72, 80, 96],
        'label': 'Milk',
      };
      const Map<String, Object> eggs = <String, Object>{
        'id': 4,
        'role': 'text',
        'rect': <int>[0, 96, 80, 120],
        'label': 'Eggs',
      };
      const List<Map<String, Object?>> layers = <Map<String, Object?>>[
        <String, Object?>{'node': 1, 'name': '/'},
      ];
      const Map<String, Object?> routerFragment = <String, Object?>{
        'current_route_name': '/',
        'arguments': null,
      };
      const Map<String, Object?> routerError = <String, Object?>{
        'error': <String, Object?>{
          'message': 'Bad state: no navigator',
          'context': 'building RouterView',
        },
      };
      const Map<String, Object?> dioFragment = <String, Object?>{
        'in_flight': <Object?>[],
        'recent_completed': <Object?>[
          <String, Object?>{
            'id': 'r1',
            'method': 'POST',
            'host': 'api.example.com',
            'path': '/items',
            'status': 201,
            'duration_ms': 82,
          },
        ],
      };

      void showNodes(List<Map<String, Object>> nodes) =>
          binding.debugSetSemanticsCaptureForTesting(
            () async =>
                SemanticsSnapshot.forTesting(nodes: nodes, routeLayers: layers),
          );
      // The document of the design with [nodes] on the screen.
      Map<String, Object?> screen(
        List<Map<String, Object>> nodes,
        Map<String, Object?> rest,
      ) => <String, Object?>{
        'core': <String, Object?>{
          'semantics': nodes,
          'route_layers': layers,
          'errors': <Object?>[
            for (final ErrorEntry entry in binding.debugErrorEntries())
              entry.toJson(),
          ],
        },
        ...rest,
      };
      // [document] less what the other extensions of this file always show.
      Map<String, Object?> ofDesign(Object? document) =>
          <String, Object?>{...document! as Map<String, Object?>}..removeWhere(
            (String namespace, _) => const <String>{
              'a',
              'b',
              'throwing',
              'oversized',
            }.contains(namespace),
          );

      final Map<Object?, Object?> documents = <Object?, Object?>{};
      // Asks for the changes since [base], checks them against a whole reply
      // and [expected], and gives the revision.
      Future<String> expectChanges(
        String base,
        Map<String, Object?> expected,
      ) async {
        final Map<String, Object?> reply = await observe(<String, String>{
          'since': base,
        });
        expect(reply.keys, <String>[
          'revision',
          'base',
          'changes',
          'stability',
        ]);
        expect(reply['base'], base);
        final Map<String, Object?> whole = await observe();
        expect(whole['revision'], reply['revision']);
        expect(_applied(documents[base], reply['changes']), whole['document']);
        expect(ofDesign(whole['document']), expected);
        documents[reply['revision']] = whole['document'];
        return reply['revision']! as String;
      }

      // The first request.
      showNodes(<Map<String, Object>>[add, count('0 items')]);
      router.show = route;
      final Map<String, Object?> first = await observe();
      expect(first.keys, <String>['revision', 'document', 'stability']);
      final String one = first['revision']! as String;
      expect(one, matches(RegExp(r'^[a-z0-9]+-[0-9]+$')));
      expect(
        ofDesign(first['document']),
        screen(
          <Map<String, Object>>[add, count('0 items')],
          <String, Object?>{'router': routerFragment},
        ),
      );
      documents[one] = first['document'];

      // A node joined, a label changed and dio became active.
      showNodes(<Map<String, Object>>[add, count('1 item'), milk]);
      dio.show = () => genesis.JsonData('dio', dioFragment);
      final String two = await expectChanges(
        one,
        screen(
          <Map<String, Object>>[add, count('1 item'), milk],
          <String, Object?>{'router': routerFragment, 'dio': dioFragment},
        ),
      );

      // The component of the router threw.
      router.show = () => throw StateError('no navigator');
      final String three = await expectChanges(
        two,
        screen(
          <Map<String, Object>>[add, count('1 item'), milk],
          <String, Object?>{'router': routerError, 'dio': dioFragment},
        ),
      );

      // The last two replies were lost, and a second item joined.
      showNodes(<Map<String, Object>>[add, count('2 items'), milk, eggs]);
      final String four = await expectChanges(
        one,
        screen(
          <Map<String, Object>>[add, count('2 items'), milk, eggs],
          <String, Object?>{'router': routerError, 'dio': dioFragment},
        ),
      );

      final int dash = one.lastIndexOf('-');
      final int number = int.parse(one.substring(dash + 1));
      expect(
        <String>[two, three, four],
        <String>[
          for (int i = 1; i <= 3; i++)
            '${one.substring(0, dash)}-${number + i}',
        ],
      );
    });

    test('carries the stability and the screenshot beside the '
        'changes', () async {
      if (!kDebugMode) return;
      addTearDown(resetScreen);
      binding.debugSetScreenshotCaptureForTesting(() async => 'AAAA');
      addTearDown(() => binding.debugSetScreenshotCaptureForTesting(null));
      final Object? held = (await observe())['revision'];

      router.show = route;
      final Map<String, Object?> obs = await observe(<String, String>{
        'since': '$held',
        'includeScreenshot': 'true',
      });

      expect(obs.keys, <String>[
        'revision',
        'base',
        'changes',
        'stability',
        'screenshot_png_b64',
      ]);
      expect(obs['stability'], containsPair('policy', 'action-relative'));
      expect(obs['screenshot_png_b64'], 'AAAA');
      final List<Object?> changes = obs['changes']! as List<Object?>;
      expect(changes, isNotEmpty);
      for (final Object? change in changes) {
        final Map<String, Object?> members = change! as Map<String, Object?>;
        for (final Object? pointer in <Object?>[
          members['path'],
          members['from'],
        ]) {
          expect('$pointer', isNot(startsWith('/stability')));
          expect('$pointer', isNot(startsWith('/screenshot_png_b64')));
        }
      }
    });

    test('is whole when since is unknown', () async {
      if (!kDebugMode) return;
      final Map<String, Object?> obs = await observe(<String, String>{
        'since': 'nobody-1',
      });
      expect(obs.keys, <String>['revision', 'document', 'stability']);
      expectWholeDocument(obs);
    });

    test('policy none waits for no frame', () async {
      if (!kDebugMode) return;
      int waits = 0;
      binding.debugSetPolicyLoopSeamsForTesting(
        waitForFrame: () async => waits++,
        nowMs: now,
      );
      addTearDown(
        () => binding.debugSetPolicyLoopSeamsForTesting(
          waitForFrame: () async {},
          nowMs: now,
        ),
      );

      final Map<String, Object?> obs = await observe(<String, String>{
        'policy': 'none',
      });

      final Map<String, Object?> stability =
          obs['stability']! as Map<String, Object?>;
      expect(stability['policy'], 'none');
      expect(stability['terminated_by'], 'none');
      expect(stability['duration_ms'], 0);
      expect(waits, 0);
      expectWholeDocument(obs);
    });
  });

  group('DiagnosticsTree', () {
    test('sibling extension is registered in debug mode', () {
      if (!kDebugMode) {
        expect(binding.debugHasRegisteredExtension(_diagExt), isFalse);
        return;
      }
      expect(binding.debugHasRegisteredExtension(_diagExt), isTrue);
    });

    test('on-demand tree: contract 1, UTC stamp, root identity, core-first '
        'registry order, idle omission, throw isolation', () async {
      if (!kDebugMode) return;
      await Future<void>.delayed(Duration.zero);
      final String body = await binding.invokeServiceExtension(
        _diagExt,
        const <String, String>{},
      );
      final Map<String, Object?> out = jsonDecode(body) as Map<String, Object?>;
      expect(out['truncated'], isFalse);
      final genesis.TreeSnapshot snap = genesis.TreeSnapshot.fromJson(
        (out['diagnostics_tree']! as Map).cast<String, Object?>(),
      );
      expect(snap.contractVersion, 1);
      expect(snap.projectedAt.isUtc, isTrue);
      expect(snap.root.componentType, 'LeonardObservation');
      expect(snap.root.id, 'leonard:observation');
      // Core first, then registry order (a, b, oversized). The idle
      // extension is omitted; the throwing extension is isolated (no
      // subtree, but the call still succeeded).
      final List<genesis.TreeNode> children = snap.root.children;
      expect(children, hasLength(4));
      expect(
        _propertyNames(children[0]),
        containsAll(<String>['route_layers', 'stability']),
      );
      // The semantics and the errors, in that order.
      expect(
        children[0].children.map((genesis.TreeNode n) => n.componentType),
        <String>['Sequence', 'Sequence'],
      );
      expect(_propertyNames(children[0]), isNot(contains('routes')));
      expect(_propertyNames(children[1]), contains('extensionA'));
      expect(_propertyNames(children[2]), contains('extensionB'));
      expect(_propertyNames(children[3]), contains('payload'));
    });

    test('every id in one diagnostics reply is distinct', () async {
      if (!kDebugMode) return;
      await Future<void>.delayed(Duration.zero);
      final String body = await binding.invokeServiceExtension(
        _diagExt,
        const <String, String>{},
      );
      final Map<String, Object?> out = jsonDecode(body) as Map<String, Object?>;
      final genesis.TreeSnapshot snap = genesis.TreeSnapshot.fromJson(
        (out['diagnostics_tree']! as Map).cast<String, Object?>(),
      );
      final List<String> ids = _nodeIds(snap.root);
      // The root, the three extensions that report, each one node, and core
      // with all it holds.
      expect(ids, hasLength(4 + _nodeIds(snap.root.children.first).length));
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('the core holds one node for each semantics record and each '
        'error', () async {
      if (!kDebugMode) return;
      final SemanticsHandle handle = binding.ensureSemantics();
      try {
        mount(const _RecordScreen());
        binding.debugAppendError('first', null);
        binding.debugAppendError('second', null);
        // Room for the whole screen.
        binding.debugSetDiagnosticsBudgetForTesting(1 << 20);
        final Map<String, Object?> live =
            jsonDecode(
                  await binding.invokeServiceExtension(
                    'ext.leonard.core.get_semantics',
                    const <String, String>{},
                  ),
                )
                as Map<String, Object?>;
        final Map<String, Object?> out =
            jsonDecode(
                  await binding.invokeServiceExtension(
                    _diagExt,
                    const <String, String>{},
                  ),
                )
                as Map<String, Object?>;
        expect(out['truncated'], isFalse);
        final genesis.TreeNode core = genesis.TreeSnapshot.fromJson(
          (out['diagnostics_tree']! as Map).cast<String, Object?>(),
        ).root.children.first;

        // What each node of the list at [index] shows as [name].
        List<Object?> shown(int index, String name) => <Object?>[
          for (final genesis.TreeNode node in core.children[index].children)
            node.properties
                .singleWhere((genesis.DiagnosticsProperty p) => p.name == name)
                .toJson()['value'],
        ];

        final List<Object?> ids = <Object?>[
          for (final Object? record in live['semantics']! as List<Object?>)
            (record! as Map<String, Object?>)['id'],
        ];
        expect(ids.length, greaterThanOrEqualTo(_RecordScreen.count));
        expect(shown(0, 'id'), ids);
        final List<int> seqs = <int>[
          for (final ErrorEntry entry in binding.debugErrorEntries()) entry.seq,
        ];
        expect(seqs.length, greaterThanOrEqualTo(2));
        expect(shown(1, 'seq'), seqs);
      } finally {
        binding.debugSetDiagnosticsBudgetForTesting(kCoreBudgetBytes);
        // Leave a small tree to the tests that follow.
        mount(const SizedBox.shrink());
        handle.dispose();
      }
    });

    test('low budget truncates from the tail; root stays decodable', () async {
      if (!kDebugMode) return;
      await Future<void>.delayed(Duration.zero);
      final String fullBody = await binding.invokeServiceExtension(
        _diagExt,
        const <String, String>{},
      );
      final Map<String, Object?> fullOut =
          jsonDecode(fullBody) as Map<String, Object?>;
      expect(fullOut['truncated'], isFalse);
      final genesis.TreeSnapshot full = genesis.TreeSnapshot.fromJson(
        (fullOut['diagnostics_tree']! as Map).cast<String, Object?>(),
      );
      final int fullBytes = utf8.encode(jsonEncode(full.toJson())).length;
      try {
        binding.debugSetDiagnosticsBudgetForTesting(fullBytes - 1);
        final String body = await binding.invokeServiceExtension(
          _diagExt,
          const <String, String>{},
        );
        final Map<String, Object?> out =
            jsonDecode(body) as Map<String, Object?>;
        expect(out['truncated'], isTrue);
        // The truncated payload must still decode under contract 1 —
        // whole extension subtrees were dropped from the tail, never
        // replaced with a marker blob.
        final genesis.TreeSnapshot snap = genesis.TreeSnapshot.fromJson(
          (out['diagnostics_tree']! as Map).cast<String, Object?>(),
        );
        expect(snap.contractVersion, 1);
        expect(snap.root.componentType, 'LeonardObservation');
        expect(snap.root.id, 'leonard:observation');
        expect(snap.root.children.length, lessThan(full.root.children.length));
        if (snap.root.children.isNotEmpty) {
          // Core-first survives truncation.
          expect(
            _propertyNames(snap.root.children.first),
            containsAll(<String>['route_layers', 'stability']),
          );
        }
      } finally {
        binding.debugSetDiagnosticsBudgetForTesting(kCoreBudgetBytes);
      }
    });

    test('budget setter rejects non-positive values', () {
      expect(
        () => binding.debugSetDiagnosticsBudgetForTesting(0),
        throwsArgumentError,
      );
      expect(
        () => binding.debugSetDiagnosticsBudgetForTesting(-1),
        throwsArgumentError,
      );
    });
  });
}
