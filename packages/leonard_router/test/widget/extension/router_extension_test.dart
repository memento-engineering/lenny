import 'dart:async';

import 'package:leonard_flutter/contract.dart';
import 'package:leonard_router/leonard_router.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Harvest the router extension's observation fragment via the perception path,
/// exactly as the binding's single observation loop does.
Map<String, Object?> _harvest(RouterExtension extension) {
  final PerceptionReader reader = PerceptionReader();
  try {
    return reader.read(extension.buildPerception());
  } finally {
    reader.dispose();
  }
}

Widget _app(GlobalKey<NavigatorState> key) => WidgetsApp(
  navigatorKey: key,
  color: const Color(0xFF000000),
  initialRoute: '/',
  onGenerateRoute: (s) => switch (s.name) {
    '/' || '/settings' => PageRouteBuilder<void>(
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
      expect(p.isPerceptionIdle(), isFalse);
      final f = _harvest(p);
      expect(f['current_route_name'], '/');
      expect(f.containsKey('stack'), isFalse);
    },
  );

  testWidgets('isPerceptionIdle is true when NavigatorState not mounted', (
    t,
  ) async {
    final p = RouterExtension(navigatorKey: GlobalKey<NavigatorState>());
    expect(p.isPerceptionIdle(), isTrue);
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
    expect(p.isPerceptionIdle(), isFalse);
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

  test(
    'isPerceptionIdle is true when neither surface yields a route',
    () async {
      final p = RouterExtension(
        navigatorKey: GlobalKey<NavigatorState>(),
        routerDelegate: _FakeDelegate(null),
      );
      expect(p.isPerceptionIdle(), isTrue);
    },
  );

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
