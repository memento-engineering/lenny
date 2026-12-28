library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genesis_tree/genesis_tree.dart' as genesis;
import 'package:leonard_flutter/contract.dart';
import 'package:leonard_router/leonard_router.dart';

class _FakeRouterExtension extends RouterExtension {
  _FakeRouterExtension(this.snapshot)
    : super(navigatorKey: GlobalKey<NavigatorState>());

  final RouteSnapshot? snapshot;

  @override
  RouteSnapshot? readSnapshot() => snapshot;
}

/// Everything one read of the router gives, by namespace. A failure of the test
/// when anything was logged.
Map<String, Map<String, Object?>> _read(RouteSnapshot? snapshot) {
  final List<String> logged = <String>[];
  final ObservationTree tree = ObservationTree(
    sources: <String, genesis.Component Function()>{
      'router': () =>
          RouterPerception(RouteSnapshotAnchor(_FakeRouterExtension(snapshot))),
    },
    log: logged.add,
  );
  try {
    final Map<String, Map<String, Object?>> fragments = tree.read();
    expect(logged, isEmpty);
    return fragments;
  } finally {
    tree.dispose();
  }
}

void main() {
  test('snapshot becomes the exact router perception shape', () {
    const RouteSnapshot snapshot = RouteSnapshot(
      currentRouteName: '/checkout/payment',
      stack: <String>['/', '/checkout', '/checkout/payment'],
      arguments: <String, Object?>{'cart_id': 42},
    );

    expect(_read(snapshot)['router'], <String, Object?>{
      'current_route_name': '/checkout/payment',
      'stack': <String>['/', '/checkout', '/checkout/payment'],
      'arguments': <String, Object?>{'cart_id': 42},
    });
  });

  test('a missing snapshot leaves the namespace out', () {
    expect(_read(null), isEmpty);
  });
}
