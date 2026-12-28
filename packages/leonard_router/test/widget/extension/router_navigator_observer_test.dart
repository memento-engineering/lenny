library;

import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genesis_tree/genesis_tree.dart' as genesis;
import 'package:leonard_flutter/contract.dart';
import 'package:leonard_router/leonard_router.dart';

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

/// A [Navigator] whose top page is named [name]. Another [name] or [id] updates
/// that page in place, because its key and its type stay.
Widget _pages(
  String name, {
  required int id,
  GlobalKey<NavigatorState>? key,
  List<NavigatorObserver> observers = const <NavigatorObserver>[],
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Navigator(
    key: key,
    observers: observers,
    pages: <Page<void>>[
      const MaterialPage<void>(name: '/', child: SizedBox.shrink()),
      MaterialPage<void>(
        key: const ValueKey<String>('item'),
        name: name,
        arguments: <String, Object?>{'id': id},
        child: const SizedBox.shrink(),
      ),
    ],
    onDidRemovePage: (_) {},
  ),
);

class _ItemArgs {
  const _ItemArgs();
}

Widget _app(
  GlobalKey<NavigatorState> key, {
  List<NavigatorObserver> observers = const <NavigatorObserver>[],
}) => MaterialApp(
  navigatorKey: key,
  navigatorObservers: observers,
  initialRoute: '/',
  routes: <String, WidgetBuilder>{
    '/': (_) => const SizedBox.shrink(),
    '/a': (_) => const SizedBox.shrink(),
    '/b': (_) => const SizedBox.shrink(),
  },
);

/// Pushes `/a` (with arguments) and `/b`, then pops `/b`.
Future<void> _pushTwoPopOne(
  WidgetTester t,
  GlobalKey<NavigatorState> key,
) async {
  unawaited(key.currentState!.pushNamed('/a', arguments: const _ItemArgs()));
  unawaited(key.currentState!.pushNamed('/b'));
  await t.pumpAndSettle();
  key.currentState!.pop();
  await t.pumpAndSettle();
}

class _PagesDelegate extends RouterDelegate<Object> with ChangeNotifier {
  _PagesDelegate(this._observer);

  final LeonardNavigatorObserver _observer;

  @override
  Object? get currentConfiguration => '/cart';

  @override
  Widget build(BuildContext context) => Navigator(
    observers: <NavigatorObserver>[_observer],
    pages: const <Page<void>>[
      MaterialPage<void>(name: '/', child: SizedBox.shrink()),
      MaterialPage<void>(name: '/cart', child: SizedBox.shrink()),
    ],
    onDidRemovePage: (_) {},
  );

  @override
  Future<void> setNewRoutePath(Object configuration) async {}

  @override
  Future<bool> popRoute() async => false;
}

void main() {
  testWidgets('observer on a MaterialApp reports its stack after two pushes '
      'and a pop', (WidgetTester t) async {
    final GlobalKey<NavigatorState> k = GlobalKey<NavigatorState>();
    final LeonardNavigatorObserver o = LeonardNavigatorObserver();
    await t.pumpWidget(_app(k, observers: <NavigatorObserver>[o]));
    final RouterExtension p = RouterExtension(
      navigatorKey: k,
      navigatorObservers: <LeonardNavigatorObserver>[o],
    );
    expect(_harvest(p)['stack'], <String>['/']);

    await _pushTwoPopOne(t, k);

    final Map<String, Object?> f = _harvest(p);
    expect(f, <String, Object?>{
      'current_route_name': '/a',
      'stack': <String>['/', '/a'],
      'arguments': '<_ItemArgs>',
      'navigators': <Object?>[
        <String, Object?>{
          'label': null,
          'stack': <Object?>[
            <String, Object?>{'name': '/', 'arguments_type': null},
            <String, Object?>{'name': '/a', 'arguments_type': '_ItemArgs'},
          ],
        },
      ],
    });
    expect(f.keys.toList(), <String>[
      'current_route_name',
      'stack',
      'arguments',
      'navigators',
    ]);
  });

  testWidgets('no observer on a MaterialApp reports the current route only', (
    WidgetTester t,
  ) async {
    final GlobalKey<NavigatorState> k = GlobalKey<NavigatorState>();
    await t.pumpWidget(_app(k));
    final RouterExtension p = RouterExtension(navigatorKey: k);

    await _pushTwoPopOne(t, k);

    expect(_harvest(p), <String, Object?>{
      'current_route_name': '/a',
      'arguments': '<_ItemArgs>',
    });
  });

  testWidgets(
    'observer on the Navigator a RouterDelegate builds supplies the stack',
    (WidgetTester t) async {
      final LeonardNavigatorObserver o = LeonardNavigatorObserver(
        label: 'checkout',
      );
      final _PagesDelegate d = _PagesDelegate(o);
      await t.pumpWidget(MaterialApp(home: Router<Object>(routerDelegate: d)));
      final RouterExtension p = RouterExtension(
        navigatorKey: GlobalKey<NavigatorState>(),
        routerDelegate: d,
        navigatorObservers: <LeonardNavigatorObserver>[o],
      );

      expect(_harvest(p), <String, Object?>{
        'current_route_name': '/cart',
        'stack': <String>['/', '/cart'],
        'arguments': null,
        'navigators': <Object?>[
          <String, Object?>{
            'label': 'checkout',
            'stack': <Object?>[
              <String, Object?>{'name': '/', 'arguments_type': null},
              <String, Object?>{'name': '/cart', 'arguments_type': null},
            ],
          },
        ],
      });
    },
  );

  testWidgets('a page updated in place is shown at the next observation', (
    WidgetTester t,
  ) async {
    final GlobalKey<NavigatorState> k = GlobalKey<NavigatorState>();
    final LeonardNavigatorObserver o = LeonardNavigatorObserver();
    Widget app(String name, int id) =>
        _pages(name, id: id, key: k, observers: <NavigatorObserver>[o]);
    Map<String, Object?> shown(String name, int id) => <String, Object?>{
      'current_route_name': name,
      'stack': <String>['/', name],
      'arguments': <String, Object?>{'id': id},
      'navigators': <Object?>[
        <String, Object?>{
          'label': null,
          'stack': <Object?>[
            <String, Object?>{'name': '/', 'arguments_type': null},
            <String, Object?>{
              'name': name,
              'arguments_type': '_Map<String, Object?>',
            },
          ],
        },
      ],
    };
    await t.pumpWidget(app('/item/1', 1));
    final ObservationTree tree = await _mount(
      RouterExtension(
        navigatorKey: k,
        navigatorObservers: <LeonardNavigatorObserver>[o],
      ),
    );
    expect(tree.read()['router'], shown('/item/1', 1));

    int notified = 0;
    addTearDown(
      o.routes.addListener((_) => notified++, fireImmediately: false),
    );
    await t.pumpWidget(app('/item/2', 2));
    await t.pumpAndSettle();

    expect(tree.read()['router'], shown('/item/2', 2));
    expect(notified, 0);
  });

  testWidgets('a page updated in place on another observed navigator is shown '
      'at the next observation', (WidgetTester t) async {
    final GlobalKey<NavigatorState> k = GlobalKey<NavigatorState>();
    final LeonardNavigatorObserver root = LeonardNavigatorObserver();
    final LeonardNavigatorObserver tabs = LeonardNavigatorObserver();
    Widget app(String name, int id) => MaterialApp(
      navigatorKey: k,
      navigatorObservers: <NavigatorObserver>[root],
      home: _pages(name, id: id, observers: <NavigatorObserver>[tabs]),
    );
    await t.pumpWidget(app('/item/1', 1));
    final ObservationTree tree = await _mount(
      RouterExtension(
        navigatorKey: k,
        navigatorObservers: <LeonardNavigatorObserver>[root, tabs],
      ),
    );
    List<Object?> namesOfTabs() {
      final Map<String, Object?> f = tree.read()['router']!;
      expect(f['current_route_name'], '/');
      final Object? second = (f['navigators']! as List<Object?>)[1];
      return <Object?>[
        for (final Object? route
            in (second! as Map<String, Object?>)['stack']! as List<Object?>)
          (route! as Map<String, Object?>)['name'],
      ];
    }

    expect(
      root.routes.current.map((Route<dynamic> r) => r.settings),
      everyElement(isNot(isA<Page<dynamic>>())),
    );
    expect(namesOfTabs(), <String>['/', '/item/1']);

    await t.pumpWidget(app('/item/2', 2));
    await t.pumpAndSettle();

    expect(namesOfTabs(), <String>['/', '/item/2']);
  });

  testWidgets('a page that arrives after the first observation is read at each '
      'observation from then on', (WidgetTester t) async {
    final GlobalKey<NavigatorState> k = GlobalKey<NavigatorState>();
    final LeonardNavigatorObserver root = LeonardNavigatorObserver();
    final LeonardNavigatorObserver shop = LeonardNavigatorObserver();
    final ValueNotifier<int> item = ValueNotifier<int>(1);
    addTearDown(item.dispose);
    await t.pumpWidget(_app(k, observers: <NavigatorObserver>[root]));
    final RouterExtension p = RouterExtension(
      navigatorKey: k,
      navigatorObservers: <LeonardNavigatorObserver>[root, shop],
    );
    final ObservationTree tree = await _mount(p);
    List<Object?> namesOfShop() {
      final Object? second =
          (tree.read()['router']!['navigators']! as List<Object?>)[1];
      return <Object?>[
        for (final Object? route
            in (second! as Map<String, Object?>)['stack']! as List<Object?>)
          (route! as Map<String, Object?>)['name'],
      ];
    }

    expect(namesOfShop(), isEmpty);
    expect(p.readsAtEachObservation(), isFalse);

    unawaited(
      k.currentState!.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/shop'),
          builder: (_) => ValueListenableBuilder<int>(
            valueListenable: item,
            builder: (_, int id, __) => _pages(
              '/item/$id',
              id: id,
              observers: <NavigatorObserver>[shop],
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(namesOfShop(), <String>['/', '/item/1']);

    int notified = 0;
    for (final LeonardNavigatorObserver o in <LeonardNavigatorObserver>[
      root,
      shop,
    ]) {
      addTearDown(
        o.routes.addListener((_) => notified++, fireImmediately: false),
      );
    }
    item.value = 2;
    await t.pumpAndSettle();

    expect(namesOfShop(), <String>['/', '/item/2']);
    expect(notified, 0);
  });

  testWidgets('a page that was up before its observer is read at each '
      'observation', (WidgetTester t) async {
    final GlobalKey<NavigatorState> k = GlobalKey<NavigatorState>();
    final LeonardNavigatorObserver o = LeonardNavigatorObserver();
    await t.pumpWidget(_pages('/item/1', id: 1, key: k));
    await t.pumpWidget(
      _pages('/item/1', id: 1, key: k, observers: <NavigatorObserver>[o]),
    );
    expect(o.navigator, same(k.currentState));
    expect(o.stack, isEmpty);
    // Mounted only now: a tree that was up before would watch the clock from
    // its first build and hide what this is about.
    final ObservationTree tree = await _mount(
      RouterExtension(
        navigatorKey: k,
        navigatorObservers: <LeonardNavigatorObserver>[o],
      ),
    );
    final Map<String, Object?> before = tree.read()['router']!;
    expect(before['current_route_name'], '/item/1');
    expect(before['arguments'], <String, Object?>{'id': 1});

    await t.pumpWidget(
      _pages('/item/2', id: 2, key: k, observers: <NavigatorObserver>[o]),
    );
    await t.pumpAndSettle();

    final Map<String, Object?> after = tree.read()['router']!;
    expect(after['current_route_name'], '/item/2');
    expect(after['arguments'], <String, Object?>{'id': 2});
    expect(o.stack, isEmpty);
  });

  testWidgets('an observer alone makes no snapshot when the top route is '
      'unnamed', (WidgetTester t) async {
    final GlobalKey<NavigatorState> k = GlobalKey<NavigatorState>();
    final LeonardNavigatorObserver o = LeonardNavigatorObserver();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: k,
        navigatorObservers: <NavigatorObserver>[o],
        home: const SizedBox.shrink(),
      ),
    );
    unawaited(
      k.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const SizedBox.shrink()),
      ),
    );
    await t.pumpAndSettle();
    final RouterExtension p = RouterExtension(
      navigatorKey: k,
      navigatorObservers: <LeonardNavigatorObserver>[o],
    );

    expect(o.stack, hasLength(2));
    expect(o.stack.last.name, 'MaterialPageRoute<void>');
    expect(_harvestOrNull(p), isNull);
    expect(p.readSnapshot(), isNull);
  });

  testWidgets('an observer alone makes no snapshot when the navigator is not '
      'mounted', (WidgetTester t) async {
    final LeonardNavigatorObserver o = LeonardNavigatorObserver()
      ..didPush(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/a'),
          builder: (_) => const SizedBox.shrink(),
        ),
        null,
      );
    final RouterExtension p = RouterExtension(
      navigatorKey: GlobalKey<NavigatorState>(),
      navigatorObservers: <LeonardNavigatorObserver>[o],
    );

    expect(o.stack, hasLength(1));
    expect(_harvestOrNull(p), isNull);
    expect(p.readSnapshot(), isNull);
  });
}
