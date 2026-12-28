import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:leonard_flutter/contract.dart';
import 'package:flutter/widgets.dart';
import 'package:genesis_tree/genesis_tree.dart' as genesis;

import 'leonard_navigator_observer.dart';
import 'route_arguments.dart';
import 'router_perception.dart';

class RouterExtension extends LeonardExtension with PerceptionExtension {
  RouterExtension({
    required this.navigatorKey,
    this.routerDelegate,
    this.navigate,
    this.navigatorObservers = const <LeonardNavigatorObserver>[],
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final RouterDelegate<Object>? routerDelegate;

  /// App-provided navigation seam for Router-API apps. When set, [_NavigateTool]
  /// drives navigation through this callback (e.g. go_router's `goNamed`)
  /// instead of Navigator-1.0 `pushNamed`, which requires an
  /// `onGenerateRoute` handler that is null under `MaterialApp.router`.
  /// Left null, the extension falls back to `pushNamed` so
  /// Navigator-1.0 apps keep working unchanged.
  final Future<void> Function(
    String routeName,
    Map<String, Object?>? arguments,
  )?
  navigate;

  /// The observers the app installed on its navigators, in the order the app
  /// lists them. The first is the primary navigator's, and its route names
  /// fill the fragment's `stack`. With none, only the current route is known.
  final List<LeonardNavigatorObserver> navigatorObservers;

  /// Counts what [navigatorObservers] report, for the perception to watch.
  final RouteChanges _changes = RouteChanges();

  /// Stops listening to [navigatorObservers], one for each.
  final List<genesis.RemoveListener> _removeListeners =
      <genesis.RemoveListener>[];

  @override
  String get namespace => 'router';

  @override
  late final List<LeonardTool> tools = [_NavigateTool(this)];

  @override
  Future<void> initialize(ExtensionContext ctx) async {
    _stopListening();
    for (final LeonardNavigatorObserver o in navigatorObservers) {
      _removeListeners.add(
        o.routes.addListener((_) => _changes.add(), fireImmediately: false),
      );
    }
  }

  @override
  Future<BusyState> busyState() async => BusyState.idle;

  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}

  @override
  Future<void> dispose() async {
    // [_changes] is not disposed: the host may take its tree down after its
    // extensions, and that tree still listens to it.
    _stopListening();
  }

  void _stopListening() {
    for (final genesis.RemoveListener remove in _removeListeners) {
      remove();
    }
    _removeListeners.clear();
  }

  /// Single source of truth for the route read shared by `router.navigate` and
  /// the perception's [RouteSnapshotAnchor]. Returns null when neither the
  /// Navigator nor the RouterDelegate yields a current route, and the
  /// perception then shows nothing. The snapshot's stack is the first of
  /// [navigatorObservers]' route names, and empty without one. Public to the
  /// package so the anchor can read it.
  RouteSnapshot? readSnapshot() => _snapshot();

  RouteSnapshot? _snapshot() {
    final _CurrentRoute? current = _readCurrentRoute() ?? _readRouterDelegate();
    // An observer alone never makes a snapshot: whether the router reports a
    // route is decided by the current route only.
    if (current == null) return null;
    return RouteSnapshot(
      currentRouteName: current.name,
      stack: navigatorObservers.isEmpty
          ? const <String>[]
          : <String>[
              for (final ObservedRoute r in navigatorObservers.first.stack)
                r.name,
            ],
      arguments: current.arguments,
    );
  }

  /// Whether something the perception shows can change with no observer
  /// reporting it, so that it has to be read at each observation: with no
  /// observer, with a router delegate, when no observer is on the navigator
  /// behind [navigatorKey], and when the current route or one an observer keeps
  /// is page-based, because Flutter updates its page in place and tells nobody.
  /// Public to the package so the perception can ask it.
  bool readsAtEachObservation() {
    if (navigatorObservers.isEmpty || routerDelegate != null) return true;
    final NavigatorState? keyed = navigatorKey.currentState;
    if (keyed == null) return true;
    final bool observed = navigatorObservers.any(
      (LeonardNavigatorObserver o) => identical(o.navigator, keyed),
    );
    if (!observed) return true;
    return <Route<dynamic>?>[
      // An observer installed after this route was pushed never heard of it.
      _topRoute(),
      for (final LeonardNavigatorObserver o in navigatorObservers)
        ...o.routes.current,
    ].any((Route<dynamic>? r) => r?.settings is Page<dynamic>);
  }

  _CurrentRoute? _readCurrentRoute() {
    final Route<dynamic>? top = _topRoute();
    final String? n = top?.settings.name;
    if (n == null) return null;
    return (name: n, arguments: routeArgumentsAsData(top!.settings.arguments));
  }

  /// The top route of the navigator behind [navigatorKey], or null while that
  /// is not mounted.
  Route<dynamic>? _topRoute() {
    Route<dynamic>? top;
    // Accepting the first route handed in visits only the top route and pops
    // nothing: this reads the current route, never a stack.
    navigatorKey.currentState?.popUntil((Route<dynamic> route) {
      top = route;
      return true;
    });
    return top;
  }

  _CurrentRoute? _readRouterDelegate() {
    final d = routerDelegate;
    if (d == null) return null;
    final c = d.currentConfiguration;
    if (c == null) return null;
    return (name: c.toString(), arguments: null);
  }

  @override
  genesis.Component buildPerception() =>
      genesis.StateNotifierProvider<RouteChanges, int>.value(
        value: _changes,
        child: RouterPerception(
          RouteSnapshotAnchor(this),
          navigatorObservers: navigatorObservers,
          readsAtEachObservation: readsAtEachObservation,
        ),
      );
}

/// The current route's name and its arguments as data.
typedef _CurrentRoute = ({String name, Object? arguments});

const Duration _frameObservationBudget = Duration(milliseconds: 250);

class _NavigateTool extends LeonardTool {
  _NavigateTool(this._extension);

  final RouterExtension _extension;

  @override
  String get name => 'navigate';

  @override
  String get description =>
      'Navigate to a requested named route. When the navigation call succeeds, '
      'ok remains true and the result preserves the request as route_name while '
      'nullable effective_route reports the observed route after redirects. '
      'effective_route_status explains why: observed means a snapshot supplied '
      'the route, unobserved means a frame arrived but the snapshot was null, '
      'and frame_timeout means no frame arrived within the observation budget.';

  @override
  JsonSchema get inputSchema => const JsonSchema({
    'type': 'object',
    'description':
        'Requests named-route navigation. A successful call keeps ok true; the '
        'result preserves the requested route_name and reports the nullable '
        'post-navigation effective_route, which may differ after a redirect. '
        'effective_route_status explains why: observed means a snapshot supplied '
        'the route, unobserved means a frame arrived but the snapshot was null, '
        'and frame_timeout means no frame arrived within the observation budget.',
    'properties': {
      'route_name': {
        'type': 'string',
        'description':
            'Route name to request. On success, result route_name preserves '
            'this request, nullable effective_route reports the observed route '
            'after redirects, and ok remains true.',
      },
      'arguments': {'type': 'object'},
    },
    'required': ['route_name'],
    'additionalProperties': false,
  });

  @override
  Future<ToolResult> call(Map<String, Object?> args) async {
    final rn = args['route_name'];
    if (rn is! String || rn.isEmpty) {
      return const ToolResult(
        ok: false,
        error: 'route_name is required and must be a String',
      );
    }
    final raw = args['arguments'];
    final routeArgs = raw is Map<String, Object?> ? raw : null;

    // Prefer the app-provided navigation seam (Router-API apps such as
    // go_router, where Navigator.onGenerateRoute is null and pushNamed cannot
    // resolve a named route).
    final navigate = _extension.navigate;
    if (navigate != null) {
      try {
        await navigate(rn, routeArgs);
        var frameTimedOut = false;
        await SchedulerBinding.instance.endOfFrame.timeout(
          _frameObservationBudget,
          onTimeout: () => frameTimedOut = true,
        );
        return _successfulNavigation(
          rn,
          effectiveRouteStatus: frameTimedOut ? 'frame_timeout' : null,
        );
      } catch (e) {
        return ToolResult(ok: false, error: 'unknown route "$rn": $e');
      }
    }

    // Fallback: Navigator-1.0 named routes (apps that supply onGenerateRoute).
    final state = _extension.navigatorKey.currentState;
    if (state == null) {
      return const ToolResult(
        ok: false,
        error: 'NavigatorState is not currently mounted',
      );
    }
    try {
      // Don't await: pushNamed's Future only resolves when the route is
      // popped, but the tool's contract is to return as soon as navigation
      // is kicked off. Synchronous failures (e.g. unknown route) still
      // surface here because Navigator asserts before returning the Future.
      unawaited(state.pushNamed<Object?>(rn, arguments: routeArgs));
      return _successfulNavigation(rn);
    } on FlutterError catch (e) {
      return ToolResult(ok: false, error: 'unknown route "$rn": ${e.message}');
    }
  }

  ToolResult _successfulNavigation(
    String requestedRoute, {
    String? effectiveRouteStatus,
  }) {
    final RouteSnapshot? snapshot = effectiveRouteStatus == 'frame_timeout'
        ? null
        : _extension.readSnapshot();
    return ToolResult(
      ok: true,
      value: <String, Object?>{
        'route_name': requestedRoute,
        'effective_route': snapshot?.currentRouteName,
        'effective_route_status':
            effectiveRouteStatus ??
            (snapshot == null ? 'unobserved' : 'observed'),
      },
    );
  }
}
