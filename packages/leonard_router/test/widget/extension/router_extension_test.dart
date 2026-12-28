import 'dart:async';

import 'package:leonard_flutter/contract.dart';
import 'package:leonard_router/leonard_router.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genesis_tree/genesis_tree.dart' as genesis;

/// Reads [extension] once through an [ObservationTree], as a host does. Null when
/// it shows nothing, and a failure of the test when anything was logged.
Map<String, Object?>? _harvestOrNull(RouterExtension extension) {
  final List<String> logged = <String>[];
  final ObservationTree tree = ObservationTree(
    sources: <String, genesis.Component Function()>{
      'router': extension.buildPerception,
    },
    log: logged.add,
  );
  try {
    final Map<String, Object?>? fragment = tree.read()['router'];
    expect(logged, isEmpty);
    return fragment;
  } finally {
    tree.dispose();
  }
}

Map<String, Object?> _harvest(RouterExtension extension) =>
    _harvestOrNull(extension)!;

/// Initializes [extension] and keeps its perception mounted in one
/// [ObservationTree] until the test ends, as a host does. The test fails when
/// anything was logged by then.
Future<ObservationTree> _mount(RouterExtension extension) async {
  await extension.initialize(ExtensionContext(namespace: 'router'));
  final List<String> logged = <String>[];
  final ObservationTree tree = ObservationTree(
    sources: <String, genesis.Component Function()>{
      'router': extension.buildPerception,
    },
    log: logged.add,
  );
  addTearDown(() {
    tree.dispose();
    expect(logged, isEmpty);
  });
  return tree;
}

Widget _app(
  GlobalKey<NavigatorState> key, {
  List<NavigatorObserver> observers = const <NavigatorObserver>[],
  Widget home = const SizedBox.shrink(),
}) => WidgetsApp(
  navigatorKey: key,
  navigatorObservers: observers,
  color: const Color(0xFF000000),
  initialRoute: '/',
  onGenerateRoute: (s) => switch (s.name) {
    '/' => PageRouteBuilder<void>(
      settings: s,
      pageBuilder: (_, __, ___) => home,
    ),
    '/settings' => PageRouteBuilder<void>(
      settings: s,
      pageBuilder: (_, __, ___) => const SizedBox.shrink(),
    ),
    _ => null,
  },
);

class _PlainArgs {
  const _PlainArgs();
}

class _JsonArgs {
  const _JsonArgs();

  Map<String, Object?> toJson() => <String, Object?>{'id': 7};
}

class _BrokenArgs {
  const _BrokenArgs();

  Map<String, Object?> toJson() => throw StateError('no data');
}

class _FakeDelegate extends RouterDelegate<Object> with ChangeNotifier {
  _FakeDelegate(this._cfg);
  Object? _cfg;

  void setConfiguration(Object? value) {
    _cfg = value;
    notifyListeners();
  }

  @override
  Object? get currentConfiguration => _cfg;
  @override
  Widget build(BuildContext c) => const SizedBox.shrink();
  @override
  Future<void> setNewRoutePath(Object c) async => _cfg = c;
  @override
  Future<bool> popRoute() async => false;
}

class _FakeCountingRouterExtension extends RouterExtension {
  _FakeCountingRouterExtension({
    required super.navigatorKey,
    super.routerDelegate,
    super.navigate,
    super.navigatorObservers,
  });

  int readSnapshotCalls = 0;

  @override
  RouteSnapshot? readSnapshot() {
    readSnapshotCalls += 1;
    return super.readSnapshot();
  }
}

void main() {
  test('namespace is router and tool name is bare "navigate"', () {
    final p = RouterExtension(navigatorKey: GlobalKey<NavigatorState>());
    expect(p.namespace, 'router');
    expect(p.tools.single.name, 'navigate');
  });

  test('busyState is always idle', () async {
    final p = RouterExtension(navigatorKey: GlobalKey<NavigatorState>());
    expect((await p.busyState()).isBusy, isFalse);
  });

  testWidgets(
    'observation has Navigator fragment with route name and no stack',
    (t) async {
      final k = GlobalKey<NavigatorState>();
      await t.pumpWidget(_app(k));
      final p = RouterExtension(navigatorKey: k);
      final f = _harvest(p);
      expect(f['current_route_name'], '/');
      expect(f.containsKey('stack'), isFalse);
    },
  );

  testWidgets('the namespace is absent while there is nothing to show and '
      'present afterwards', (t) async {
    final k = GlobalKey<NavigatorState>();
    final p = RouterExtension(navigatorKey: k);
    final List<String> logged = <String>[];
    final ObservationTree tree = ObservationTree(
      sources: <String, genesis.Component Function()>{
        'router': p.buildPerception,
      },
      log: logged.add,
    );
    addTearDown(tree.dispose);

    expect(tree.read(), isNot(contains('router')));

    await t.pumpWidget(_app(k));

    expect(tree.read()['router']!['current_route_name'], '/');
    expect(logged, isEmpty);
  });

  testWidgets('navigate pushes named route and reports effective route', (
    t,
  ) async {
    final k = GlobalKey<NavigatorState>();
    await t.pumpWidget(_app(k));
    final p = RouterExtension(navigatorKey: k);
    final r = await p.tools.single.call({
      'route_name': '/settings',
      'arguments': {'tab': 'profile'},
    });
    expect(r.ok, isTrue);
    expect(r.value, {
      'route_name': '/settings',
      'effective_route': '/settings',
      'effective_route_status': 'observed',
    });
    await t.pumpAndSettle();
    final f = _harvest(p);
    expect(f['current_route_name'], '/settings');
    expect(f['arguments'], {'tab': 'profile'});
  });

  testWidgets('navigate to unknown route returns ok:false', (t) async {
    final k = GlobalKey<NavigatorState>();
    await t.pumpWidget(_app(k));
    final p = RouterExtension(navigatorKey: k);
    final r = await p.tools.single.call({'route_name': '/nope'});
    expect(r.ok, isFalse);
    expect(r.error, contains('/nope'));
  });

  testWidgets('navigate uses the navigation seam when provided', (t) async {
    String? gotName;
    Map<String, Object?>? gotArgs;
    final p = _FakeCountingRouterExtension(
      navigatorKey: GlobalKey<NavigatorState>(),
      navigate: (name, args) async {
        gotName = name;
        gotArgs = args;
      },
    );
    final invocation = p.tools.single.call({
      'route_name': 'settings',
      'arguments': {'tab': 'profile'},
    });
    await t.pump();
    await t.pump();
    final r = await invocation;
    expect(r.ok, isTrue);
    expect(r.value, {
      'route_name': 'settings',
      'effective_route': null,
      'effective_route_status': 'unobserved',
    });
    expect(p.readSnapshotCalls, 1);
    expect(gotName, 'settings');
    expect(gotArgs, {'tab': 'profile'});
  });

  testWidgets(
    'navigate times out frame observation without reading a snapshot',
    (t) async {
      final p = _FakeCountingRouterExtension(
        navigatorKey: GlobalKey<NavigatorState>(),
        routerDelegate: _FakeDelegate('/pre-redirect'),
        navigate: (name, args) async {},
      );
      final stopwatch = Stopwatch()..start();

      final ToolResult r = (await t.runAsync(
        () => p.tools.single.call({'route_name': 'settings'}),
      ))!;
      stopwatch.stop();

      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 1)));
      expect(r.ok, isTrue);
      expect(r.value, {
        'route_name': 'settings',
        'effective_route': null,
        'effective_route_status': 'frame_timeout',
      });
      expect(p.readSnapshotCalls, 0);
    },
    timeout: const Timeout(Duration(seconds: 2)),
  );

  testWidgets(
    'navigate reports redirected effective route from shared snapshot',
    (t) async {
      final delegate = _FakeDelegate('/home');
      final p = _FakeCountingRouterExtension(
        navigatorKey: GlobalKey<NavigatorState>(),
        routerDelegate: delegate,
        navigate: (name, args) async {
          expect(name, 'settings');
          SchedulerBinding.instance.addPostFrameCallback((_) {
            delegate.setConfiguration('/login');
          });
        },
      );

      final invocation = p.tools.single.call({'route_name': 'settings'});
      await t.pump();
      await t.pump();
      final r = await invocation;

      expect(r.ok, isTrue);
      expect(r.value, {
        'route_name': 'settings',
        'effective_route': '/login',
        'effective_route_status': 'observed',
      });
      expect(p.readSnapshotCalls, 1);

      final f = _harvest(p);
      final value = r.value! as Map<String, Object?>;
      expect(f['current_route_name'], value['effective_route']);
    },
  );

  test('navigate seam errors surface as ok:false', () async {
    final p = RouterExtension(
      navigatorKey: GlobalKey<NavigatorState>(),
      navigate: (name, args) async =>
          throw StateError('no GoRoute named "$name"'),
    );
    final r = await p.tools.single.call({'route_name': 'nope'});
    expect(r.ok, isFalse);
    expect(r.error, contains('nope'));
  });

  testWidgets('seam is preferred over Navigator pushNamed when both present', (
    t,
  ) async {
    final k = GlobalKey<NavigatorState>();
    await t.pumpWidget(_app(k));
    var seamCalled = false;
    final p = RouterExtension(
      navigatorKey: k,
      navigate: (name, args) async => seamCalled = true,
    );
    final invocation = p.tools.single.call({'route_name': '/settings'});
    await t.pump();
    await t.pump();
    final r = await invocation;
    expect(r.ok, isTrue);
    expect(r.value, {
      'route_name': '/settings',
      'effective_route': '/',
      'effective_route_status': 'observed',
    });
    expect(seamCalled, isTrue);
    // The seam handled navigation; Navigator-1.0 pushNamed must NOT have run,
    // so the Navigator stack is untouched (still at root).
    await t.pumpAndSettle();
    final f = _harvest(p);
    expect(f['current_route_name'], '/');
  });

  test('navigate advertises requested and effective route semantics', () {
    final tool = RouterExtension(
      navigatorKey: GlobalKey<NavigatorState>(),
    ).tools.single;
    final schema = tool.inputSchema.raw;
    final description = tool.description.toLowerCase();
    final schemaDescription = (schema['description']! as String).toLowerCase();
    final navigationSemantics = allOf(
      contains('request'),
      contains('nullable'),
      contains('effective_route'),
      contains('redirect'),
      contains('ok'),
      contains('true'),
    );
    final statusSemantics = allOf(
      contains('effective_route_status'),
      contains('observed'),
      contains('unobserved'),
      contains('frame_timeout'),
    );

    expect(description, allOf(navigationSemantics, statusSemantics));
    expect(schemaDescription, allOf(navigationSemantics, statusSemantics));
  });

  test('declarative-only: reads RouterDelegate.currentConfiguration', () async {
    final p = RouterExtension(
      navigatorKey: GlobalKey<NavigatorState>(),
      routerDelegate: _FakeDelegate('/checkout/payment'),
    );
    final f = _harvest(p);
    expect(f['current_route_name'], '/checkout/payment');
    expect(f.containsKey('stack'), isFalse);
    expect(f['arguments'], isNull);
  });

  testWidgets('mixed: imperative wins when Navigator is mounted', (t) async {
    final k = GlobalKey<NavigatorState>();
    await t.pumpWidget(_app(k));
    final p = RouterExtension(
      navigatorKey: k,
      routerDelegate: _FakeDelegate('/declarative'),
    );
    final f = _harvest(p);
    expect(f['current_route_name'], '/');
  });

  test('declarative fallback when Navigator unmounted', () async {
    final p = RouterExtension(
      navigatorKey: GlobalKey<NavigatorState>(),
      routerDelegate: _FakeDelegate('/fallback'),
    );
    final f = _harvest(p);
    expect(f['current_route_name'], '/fallback');
  });

  test('shows nothing when neither surface yields a route', () async {
    final p = RouterExtension(
      navigatorKey: GlobalKey<NavigatorState>(),
      routerDelegate: _FakeDelegate(null),
    );
    expect(_harvestOrNull(p), isNull);
  });

  group('when the router is built', () {
    testWidgets('a second observation with no navigation does not build the '
        'router', (t) async {
      final k = GlobalKey<NavigatorState>();
      final o = LeonardNavigatorObserver();
      await t.pumpWidget(_app(k, observers: [o]));
      final p = _FakeCountingRouterExtension(
        navigatorKey: k,
        navigatorObservers: [o],
      );
      final ObservationTree tree = await _mount(p);

      final Map<String, Object?> first = tree.read()['router']!;
      final int reads = p.readSnapshotCalls;
      expect(first['current_route_name'], '/');

      expect(tree.read()['router'], first);
      expect(tree.read()['router'], first);
      expect(p.readSnapshotCalls, reads);
    });

    testWidgets('a tree mounted before the navigator stops reading at each '
        'observation once it is up', (t) async {
      final k = GlobalKey<NavigatorState>();
      final o = LeonardNavigatorObserver();
      final p = _FakeCountingRouterExtension(
        navigatorKey: k,
        navigatorObservers: [o],
      );
      final ObservationTree tree = await _mount(p);

      final int mounted = p.readSnapshotCalls;
      expect(tree.read(), isNot(contains('router')));
      expect(p.readSnapshotCalls, mounted + 1);
      expect(tree.read(), isNot(contains('router')));
      expect(p.readSnapshotCalls, mounted + 2);

      await t.pumpWidget(_app(k, observers: [o]));

      expect(tree.read()['router']!['current_route_name'], '/');
      final int up = p.readSnapshotCalls;
      expect(tree.read()['router']!['current_route_name'], '/');
      expect(p.readSnapshotCalls, up);
    });

    testWidgets('a push and a pop between two observations are shown at the '
        'second', (t) async {
      final k = GlobalKey<NavigatorState>();
      final o = LeonardNavigatorObserver();
      await t.pumpWidget(_app(k, observers: [o]));
      final ObservationTree tree = await _mount(
        RouterExtension(navigatorKey: k, navigatorObservers: [o]),
      );
      final Map<String, Object?> before = tree.read()['router']!;
      expect(before['current_route_name'], '/');
      expect(before['stack'], ['/']);

      unawaited(k.currentState!.pushNamed('/settings'));
      await t.pumpAndSettle();
      final Map<String, Object?> pushed = tree.read()['router']!;
      expect(pushed['current_route_name'], '/settings');
      expect(pushed['stack'], ['/', '/settings']);

      k.currentState!.pop();
      await t.pumpAndSettle();
      final Map<String, Object?> popped = tree.read()['router']!;
      expect(popped['current_route_name'], '/');
      expect(popped['stack'], ['/']);
    });

    testWidgets('a router delegate is read at each observation', (t) async {
      final k = GlobalKey<NavigatorState>();
      final o = LeonardNavigatorObserver();
      await t.pumpWidget(_app(k, observers: [o]));
      // With no name on top, the current route comes from the delegate.
      unawaited(
        k.currentState!.push(
          PageRouteBuilder<void>(
            pageBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
        ),
      );
      await t.pumpAndSettle();
      final delegate = _FakeDelegate('/cart');
      final ObservationTree tree = await _mount(
        RouterExtension(
          navigatorKey: k,
          routerDelegate: delegate,
          navigatorObservers: [o],
        ),
      );
      // Nothing but the delegate asks for the read at each observation.
      expect(
        RouterExtension(
          navigatorKey: k,
          navigatorObservers: [o],
        ).readsAtEachObservation(),
        isFalse,
      );
      expect(tree.read()['router']!['current_route_name'], '/cart');

      delegate.setConfiguration('/checkout');

      expect(tree.read()['router']!['current_route_name'], '/checkout');
    });

    testWidgets('a push on a keyed navigator with no observer is shown at the '
        'next observation', (t) async {
      final k = GlobalKey<NavigatorState>();
      final o = LeonardNavigatorObserver();
      await t.pumpWidget(
        _app(
          k,
          home: Navigator(
            observers: [o],
            onGenerateRoute: (s) => PageRouteBuilder<void>(
              settings: s,
              pageBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
        ),
      );
      expect(o.navigator, isNotNull);
      expect(o.navigator, isNot(same(k.currentState)));
      final ObservationTree tree = await _mount(
        RouterExtension(navigatorKey: k, navigatorObservers: [o]),
      );
      expect(tree.read()['router']!['current_route_name'], '/');

      unawaited(k.currentState!.pushNamed('/settings'));
      await t.pumpAndSettle();

      expect(tree.read()['router']!['current_route_name'], '/settings');
    });

    testWidgets('a push on a second observed navigator is shown at the next '
        'observation', (t) async {
      final k = GlobalKey<NavigatorState>();
      final tabsKey = GlobalKey<NavigatorState>();
      final root = LeonardNavigatorObserver(label: 'root');
      final tabs = LeonardNavigatorObserver(label: 'tabs');
      await t.pumpWidget(
        _app(
          k,
          observers: [root],
          home: Navigator(
            key: tabsKey,
            observers: [tabs],
            onGenerateRoute: (s) => PageRouteBuilder<void>(
              settings: s,
              pageBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
        ),
      );
      final p = RouterExtension(
        navigatorKey: k,
        navigatorObservers: [root, tabs],
      );
      final ObservationTree tree = await _mount(p);
      Map<String, Object?> navigator(String label, List<String> names) => {
        'label': label,
        'stack': [
          for (final name in names) {'name': name, 'arguments_type': null},
        ],
      };
      expect(tree.read()['router']!['navigators'], [
        navigator('root', ['/']),
        navigator('tabs', ['/']),
      ]);
      // The clock is not watched, so only the second observer can report it.
      expect(p.readsAtEachObservation(), isFalse);

      unawaited(tabsKey.currentState!.pushNamed('/orders'));
      await t.pumpAndSettle();

      expect(p.readsAtEachObservation(), isFalse);
      expect(tree.read()['router']!['navigators'], [
        navigator('root', ['/']),
        navigator('tabs', ['/', '/orders']),
      ]);
    });

    testWidgets('with no observer the router is built at each observation and '
        'has no stack', (t) async {
      final k = GlobalKey<NavigatorState>();
      await t.pumpWidget(_app(k));
      final p = _FakeCountingRouterExtension(navigatorKey: k);
      final ObservationTree tree = await _mount(p);

      for (var i = 0; i < 2; i++) {
        final int reads = p.readSnapshotCalls;
        final Map<String, Object?> f = tree.read()['router']!;
        expect(p.readSnapshotCalls, reads + 1);
        expect(f['current_route_name'], '/');
        expect(f, isNot(contains('stack')));
      }
    });

    testWidgets('the router is left out until a route is known with an '
        'observer installed', (t) async {
      final k = GlobalKey<NavigatorState>();
      final o = LeonardNavigatorObserver();
      final ObservationTree tree = await _mount(
        RouterExtension(navigatorKey: k, navigatorObservers: [o]),
      );
      expect(tree.read(), isNot(contains('router')));

      await t.pumpWidget(_app(k, observers: [o]));

      expect(tree.read(), contains('router'));
    });

    testWidgets('after dispose a route change does not build the router', (
      t,
    ) async {
      final k = GlobalKey<NavigatorState>();
      final o = LeonardNavigatorObserver();
      await t.pumpWidget(_app(k, observers: [o]));
      final p = _FakeCountingRouterExtension(
        navigatorKey: k,
        navigatorObservers: [o],
      );
      final ObservationTree tree = await _mount(p);
      await p.initialize(ExtensionContext(namespace: 'router'));
      expect(o.routes.hasListeners, isTrue);
      tree.read();
      final int reads = p.readSnapshotCalls;

      await p.dispose();
      expect(o.routes.hasListeners, isFalse);
      unawaited(k.currentState!.pushNamed('/settings'));
      await t.pumpAndSettle();
      tree.read();

      expect(p.readSnapshotCalls, reads);
    });

    testWidgets('arguments changed in place are shown as they were at the last '
        'route change', (t) async {
      final k = GlobalKey<NavigatorState>();
      final o = LeonardNavigatorObserver();
      await t.pumpWidget(_app(k, observers: [o]));
      final ObservationTree tree = await _mount(
        RouterExtension(navigatorKey: k, navigatorObservers: [o]),
      );
      final args = <String, Object?>{'tab': 'profile'};
      unawaited(k.currentState!.pushNamed('/settings', arguments: args));
      await t.pumpAndSettle();
      expect(tree.read()['router']!['arguments'], {'tab': 'profile'});

      args['tab'] = 'billing';
      expect(tree.read()['router']!['arguments'], {'tab': 'profile'});

      unawaited(k.currentState!.pushNamed('/settings'));
      await t.pumpAndSettle();
      k.currentState!.pop();
      await t.pumpAndSettle();
      expect(tree.read()['router']!['arguments'], {'tab': 'billing'});
    });
  });

  group('route arguments as data', () {
    testWidgets('a DateTime in a map costs only itself', (t) async {
      final k = GlobalKey<NavigatorState>();
      await t.pumpWidget(_app(k));
      final p = RouterExtension(navigatorKey: k);

      unawaited(
        k.currentState!.pushNamed(
          '/settings',
          arguments: <String, Object?>{
            'tab': 'profile',
            'since': DateTime(2026),
            'page': 3,
          },
        ),
      );
      await t.pumpAndSettle();

      final f = _harvest(p);
      expect(f['current_route_name'], '/settings');
      expect(f['arguments'], {
        'tab': 'profile',
        'since': '<DateTime>',
        'page': 3,
      });
    });

    testWidgets('an object is shown by its toJson(), or by its type name', (
      t,
    ) async {
      final k = GlobalKey<NavigatorState>();
      await t.pumpWidget(_app(k));
      final p = RouterExtension(navigatorKey: k);

      unawaited(
        k.currentState!.pushNamed('/settings', arguments: const _PlainArgs()),
      );
      await t.pumpAndSettle();
      expect(_harvest(p)['arguments'], '<_PlainArgs>');

      unawaited(
        k.currentState!.pushNamed('/settings', arguments: const _JsonArgs()),
      );
      await t.pumpAndSettle();
      expect(_harvest(p)['arguments'], {'id': 7});
    });

    testWidgets('a toJson() that throws does not fail a navigation', (t) async {
      final k = GlobalKey<NavigatorState>();
      await t.pumpWidget(_app(k));
      final p = RouterExtension(
        navigatorKey: k,
        navigate: (name, args) async {
          unawaited(
            k.currentState!.pushNamed(
              name,
              arguments: <String, Object?>{
                'item': const _BrokenArgs(),
                'tab': 'profile',
              },
            ),
          );
        },
      );

      final invocation = p.tools.single.call({'route_name': '/settings'});
      await t.pump();
      await t.pump();
      final r = await invocation;

      expect(r.ok, isTrue);
      expect(r.value, {
        'route_name': '/settings',
        'effective_route': '/settings',
        'effective_route_status': 'observed',
      });
      expect(_harvest(p)['arguments'], {
        'item': '<_BrokenArgs>',
        'tab': 'profile',
      });
    });
  });
}
