import 'package:flutter/widgets.dart';
import 'package:genesis_tree/genesis_tree.dart' show StateNotifier;

/// One route on a navigator's stack, as a [LeonardNavigatorObserver] saw it.
@immutable
class ObservedRoute {
  /// Creates an observed route entry.
  const ObservedRoute._({required this.name, required this.argumentsType});

  /// Reads [route]'s current settings: its name, or its runtime type when it
  /// has none, and the runtime type of its arguments.
  factory ObservedRoute.of(Route<dynamic> route) => ObservedRoute._(
    name: route.settings.name ?? route.runtimeType.toString(),
    argumentsType: route.settings.arguments?.runtimeType.toString(),
  );

  /// The route's settings name, or its runtime type when it is unnamed.
  final String name;

  /// The runtime type of the route's arguments, or null when it has none.
  final String? argumentsType;

  /// The entry as the router fragment serializes it.
  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'arguments_type': argumentsType,
  };
}

/// Holds the routes of one navigator, bottom to top, and tells its listeners
/// at each notification of that navigator.
///
/// It holds the routes and not what was read from them, because the settings of
/// a page-based route change in place.
final class NavigatorRoutes extends StateNotifier<List<Route<dynamic>>> {
  /// Starts with no routes.
  NavigatorRoutes() : super(const <Route<dynamic>>[]);

  /// The routes now, top last. Unmodifiable.
  List<Route<dynamic>> get current => state;

  /// Has [routes] take the place of the current ones.
  void show(List<Route<dynamic>> routes) =>
      state = List<Route<dynamic>>.unmodifiable(routes);
}

/// Keeps a navigator's real route stack from its own notifications.
///
/// Flutter's navigator exposes no public route history, so the stack is kept
/// out of band: the navigator calls [didPush], [didPop], [didReplace] and
/// [didRemove] as its history changes, and [stack] reads the tracked routes
/// synchronously. The observer never calls the navigator.
///
/// The app installs one observer per navigator (Flutter attaches an observer
/// to at most one navigator) through `MaterialApp.navigatorObservers`,
/// `Navigator.observers`, or the `observers` of the Navigator its
/// RouterDelegate builds, and passes the same instances to
/// `RouterExtension(navigatorObservers: ...)`.
class LeonardNavigatorObserver extends NavigatorObserver {
  /// Creates an observer for one navigator, named by [label].
  LeonardNavigatorObserver({this.label});

  /// The name the app gives this navigator (for example the name of the key
  /// it gave it), or null when it gives none.
  final String? label;

  /// The tracked routes, bottom to top. `RouterExtension` listens to it, and
  /// so hears of every notification of the navigator.
  final NavigatorRoutes routes = NavigatorRoutes();

  /// The navigator's route stack, top last.
  ///
  /// Derived on read from each route's current settings, so a page-based route
  /// whose page changes reports its current name. The list is unmodifiable.
  List<ObservedRoute> get stack =>
      List<ObservedRoute>.unmodifiable(routes.current.map(ObservedRoute.of));

  /// This navigator as the router fragment's `navigators` lists it.
  Map<String, Object?> toJson() => <String, Object?>{
    'label': label,
    'stack': <Object?>[for (final ObservedRoute e in stack) e.toJson()],
  };

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _change((List<Route<dynamic>> now) => now.add(route));
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _change((List<Route<dynamic>> now) => now.remove(route));
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _change((List<Route<dynamic>> now) => now.remove(route));
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _change((List<Route<dynamic>> now) {
      final int index = oldRoute == null ? -1 : now.indexOf(oldRoute);
      if (index < 0) {
        // The old route was never seen; the new one is on the navigator all the
        // same, so it is reported rather than lost.
        if (newRoute != null) now.add(newRoute);
      } else if (newRoute == null) {
        now.removeAt(index);
      } else {
        now[index] = newRoute;
      }
    });
  }

  /// Shows a copy of the routes after [edit], also when it is equal to what was
  /// there: a route this never saw may be the navigator's current one, and
  /// whoever reads that has to hear that it changed.
  void _change(void Function(List<Route<dynamic>> now) edit) {
    final List<Route<dynamic>> now = routes.current.toList();
    edit(now);
    routes.show(now);
  }
}
