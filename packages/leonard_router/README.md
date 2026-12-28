# leonard_router

A reference extension for [Leonard](https://github.com/memento-engineering/lenny) — reports the
current route and, when the app installs a `LeonardNavigatorObserver`, the route stack that observer
keeps, as an observation fragment, and adds a `router.navigate` tool.

Add it to a Flutter app that already installs `leonard_flutter`, then register it with the binding.
See the [Leonard README](https://github.com/memento-engineering/lenny#write-an-extension) for usage.

## The route stack

Flutter's navigator does not publish its route history, so the stack is the observer's: a
`LeonardNavigatorObserver` the app installs on its navigator keeps it from the navigator's own push,
pop, replace and remove notifications. The fragment's `stack` lists that observer's route names, top
last, and `navigators` lists each installed observer with each route's name and its arguments' type.

Without the observer only the current route is known: the fragment reports `current_route_name` and
`arguments`, and has no `stack`.

Pass the same observer to the navigator and to the extension.

### On a MaterialApp

```dart
final navigatorKey = GlobalKey<NavigatorState>();
final routerObserver = LeonardNavigatorObserver();

MaterialApp(
  navigatorKey: navigatorKey,
  navigatorObservers: [routerObserver],
  routes: routes,
);

RouterExtension(navigatorKey: navigatorKey, navigatorObservers: [routerObserver]);
```

### On a Navigator

```dart
Navigator(
  key: navigatorKey,
  observers: [routerObserver],
  onGenerateRoute: onGenerateRoute,
);

RouterExtension(navigatorKey: navigatorKey, navigatorObservers: [routerObserver]);
```

### On the Navigator a RouterDelegate builds

An app on the Router API installs the observer on the Navigator its delegate builds. The current
route still comes from the delegate's `currentConfiguration`; the stack comes from the observer.

```dart
class AppRouterDelegate extends RouterDelegate<Object> with ChangeNotifier {
  @override
  Widget build(BuildContext context) => Navigator(
    key: navigatorKey,
    observers: [routerObserver],
    pages: pages,
    onDidRemovePage: onDidRemovePage,
  );
  // ...
}

RouterExtension(
  navigatorKey: navigatorKey,
  routerDelegate: delegate,
  navigatorObservers: [routerObserver],
);
```

### Several navigators

Flutter attaches an observer to one navigator only, so an app with several navigators makes one
observer per navigator and gives each a `label`, for example the name of its key:
`LeonardNavigatorObserver(label: 'tabs')`. The extension lists them under `navigators` in the order
the app passes them; the first one's route names fill `stack`.

## The current route's arguments

The fragment's `arguments` holds the current route's arguments as data. Null, booleans, finite
numbers, strings, lists and maps with string keys are shown as they are. A set is shown as a list,
an enum by its name unless it has a `toJson()`, and an object with a `toJson()` by what that
returns.

A value that is not data is shown as its type name in angle brackets, such as `<DateTime>`: an
object with no `toJson()`, a map with a key that is not a string, a number that is not finite, an
`Iterable` that is neither a list nor a set, and a value met again inside itself. So is a value
whose own code throws while it is read. Only that value is replaced; what stands around it is still
shown.

The extension calls `toJson()` when the router's fragment is built, and again when `router.navigate`
reports the route, so keep it quick and free of side effects. An object that a `toJson()` returns is
not asked for its own, and at most 16 `toJson()` calls stand inside one another.

The fragment is built at a route change when an observer is on the navigator behind `navigatorKey`,
no router delegate is set, and neither the current route nor an observed one is page-based. It is
built at each observation otherwise. In the first case an arguments object whose data changes in
place is shown as it was at the last route change.
