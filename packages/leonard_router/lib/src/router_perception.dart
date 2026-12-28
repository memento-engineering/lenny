library;

import 'package:leonard_flutter/contract.dart';
import 'package:genesis_tree/data.dart' as genesis;
import 'package:genesis_tree/genesis_tree.dart' as genesis;

import 'leonard_navigator_observer.dart';
import 'router_extension.dart';

/// Perception-native build for the router fragment.
///
/// Mirrors dio's `DioPerception`: a [genesis.StatelessComponent] whose [build]
/// emits a `Node('router', …)`. Unlike dio (which reads a plain interceptor
/// model), the router's state lives in Flutter's Navigator/RouterDelegate, so
/// each build reads a synchronous [RouteSnapshot] through a
/// [PerceptionAnchor]. It stays mounted. Its fragment is built when a route
/// changed while [readsAtEachObservation] gives false, and once for each
/// observation otherwise. It shows nothing while there is no snapshot.
///
/// The route stack is the installed [LeonardNavigatorObserver]'s, top last:
/// `stack` holds the first observer's route names, and `navigators` lists every
/// installed observer under its label with each route's name and arguments'
/// type. Without an observer only the current route is known, and the fragment
/// carries no `stack` member.
class RouterPerception extends genesis.StatelessComponent {
  /// Creates a router perception backed by [_anchor], listing
  /// [navigatorObservers] under `navigators`.
  const RouterPerception(
    this._anchor, {
    this.navigatorObservers = const <LeonardNavigatorObserver>[],
    this.readsAtEachObservation,
  });

  final PerceptionAnchor<RouteSnapshot?> _anchor;

  /// The observers the app installed on its navigators, in its order.
  final List<LeonardNavigatorObserver> navigatorObservers;

  /// Whether something this shows can change with no observer reporting it.
  /// Asked in each build, and null means always.
  ///
  /// A caller that gives it mounts this beneath a provider of [RouteChanges].
  final bool Function()? readsAtEachObservation;

  @override
  genesis.Component build(genesis.BuildContext ctx) {
    final bool Function()? atEachObservation = readsAtEachObservation;
    if (atEachObservation != null && navigatorObservers.isNotEmpty) {
      ctx.watch<int>();
    }
    // In a component of its own, because a watch lasts as long as its element.
    // The tree is mounted before the navigator is, so the first build needs the
    // clock, and a later one that does not drops it with this child.
    return atEachObservation?.call() ?? true
        ? genesis.Consumer<ObservationTime>(builder: (_, __, ___) => _read())
        : _read();
  }

  genesis.Component _read() {
    final RouteSnapshot? snap = _anchor.read();
    if (snap == null) return const genesis.Fragment();
    // The stack is reported only when an observer kept one; an absent stack
    // says it is unknown, where an empty one would claim a fact.
    return genesis.Node(
      'router',
      children: <genesis.Component>[
        genesis.Field('current_route_name', snap.currentRouteName),
        if (snap.stack.isNotEmpty) genesis.JsonData('stack', snap.stack),
        genesis.JsonData('arguments', snap.arguments),
        if (navigatorObservers.isNotEmpty)
          genesis.JsonData('navigators', <Object?>[
            for (final LeonardNavigatorObserver o in navigatorObservers)
              o.toJson(),
          ]),
      ],
    );
  }
}

/// Counts the route changes that every observer of one [RouterExtension] saw.
final class RouteChanges extends genesis.StateNotifier<int> {
  /// Starts at 0.
  RouteChanges() : super(0);

  /// Counts one more change.
  void add() => state++;
}

/// Concrete [PerceptionAnchor] that reads the router's shared route snapshot.
///
/// Wraps the [RouterExtension] and delegates to its single source of truth for the
/// Navigator/RouterDelegate read, so the perception and `router.navigate` can
/// never drift.
class RouteSnapshotAnchor implements PerceptionAnchor<RouteSnapshot?> {
  /// Creates an anchor over [_extension].
  const RouteSnapshotAnchor(this._extension);

  final RouterExtension _extension;

  @override
  RouteSnapshot? read() => _extension.readSnapshot();
}
