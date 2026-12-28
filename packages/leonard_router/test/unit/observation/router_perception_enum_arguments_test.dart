library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genesis_tree/genesis_tree.dart' as genesis;
import 'package:leonard_flutter/contract.dart';
import 'package:leonard_router/leonard_router.dart';

enum _Tab { profile }

class _EnumArgumentsExtension extends RouterExtension {
  _EnumArgumentsExtension() : super(navigatorKey: GlobalKey<NavigatorState>());

  @override
  RouteSnapshot? readSnapshot() => const RouteSnapshot(
    currentRouteName: '/account',
    stack: <String>['/account'],
    arguments: <String, Object?>{'tab': _Tab.profile},
  );
}

void main() {
  test('an enum in the route arguments is sent by its name', () {
    final ObservationTree tree = ObservationTree(
      sources: <String, genesis.Component Function()>{
        'router': () =>
            RouterPerception(RouteSnapshotAnchor(_EnumArgumentsExtension())),
      },
      log: printOnFailure,
    );
    addTearDown(tree.dispose);

    expect(tree.read()['router'], <String, Object?>{
      'current_route_name': '/account',
      'stack': <String>['/account'],
      'arguments': <String, Object?>{'tab': 'profile'},
    });
  });
}
