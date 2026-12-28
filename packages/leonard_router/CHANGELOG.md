# Changelog

## Unreleased

- The router builds its fragment when a route changes, and no longer at each
  observation, where a `LeonardNavigatorObserver` is on the navigator behind
  `navigatorKey`, no router delegate is set, and neither the current route nor
  an observed one is page-based. There an arguments object that changes in
  place is shown as it was at the last route change.
- **Breaking:** an extension builds its perception once, and the host keeps it
  mounted. `buildPerception()` is called one time, and `prepareForObservation()`
  and `isPerceptionIdle()` are gone from `PerceptionExtension`.
  Migration: read state in the component's `build` and not in
  `buildPerception()`; build `const Fragment()` when there is nothing to show;
  watch `ObservationTime` for anything read at the moment of the observation;
  and record a change when it happens.
- The router shows any route argument as data. A route's `arguments` used to be
  null unless they were a map, and one value JSON cannot hold, such as a
  `DateTime`, left the whole router fragment out. An object is now shown by what
  its `toJson()` returns, a set as a list, and a value that is not data as its
  type name in angle brackets, such as `<DateTime>`.
- Needs `genesis_tree` 0.7.0-dev.3 or newer.
- **Breaking:** observation trees are built from `genesis_tree` and its data
  renderer; `genesis_perception` is retired and no longer a dependency.
  Migration for an extension author: extend `StatelessComponent` and take a
  `BuildContext` in place of `StatelessPerception` and `PerceptionContext`;
  import `Node` and `Field` from `package:genesis_tree/data.dart`; put a list
  or a map in a `JsonData`, because a `Field` now takes only a scalar; and read
  a component with `ObservationTree` in place of mounting and serializing it by
  hand.
- An enum in a route's `arguments` is sent by its name. It could not be encoded
  before, and the router fragment was left out.

## 0.6.0-dev.1

- **Breaking (fragment):** the router fragment's `stack` comes only from an
  installed `LeonardNavigatorObserver`. Without one, and for a missing route
  snapshot, the fragment carries no `stack` member, where it used to carry the
  top route alone, the router delegate's configuration as a one-entry list, or
  `[]`. `current_route_name` and `arguments` are unchanged (lenny-7j5wr).
  Migration: install a `LeonardNavigatorObserver` on the app's navigator and
  pass it to `RouterExtension(navigatorObservers: [...])`.
- **Added:** `LeonardNavigatorObserver`, a `NavigatorObserver` that keeps a
  navigator's route stack from its push, pop, replace and remove
  notifications, and `ObservedRoute`, one entry of that stack.
- **Added:** the optional `RouterExtension(navigatorObservers:)` and
  `RouterPerception(navigatorObservers:)` parameters.
- **Added:** the fragment's `navigators` member, listing each installed
  observer under its label with each route's name and its arguments' type.

## 0.5.0

Stable promotion of `0.5.0-dev.1`: the same content, published on the stable rung on Nico's promotion call (2026-10-15), after the Android (Pixel 7a), iOS 26.5 simulator and macOS live suites passed. The prerelease entries below carry the full list.

## 0.5.0-dev.1

- **Breaking:** `RouterPerception` is now a Genesis `StatelessComponent`
  (was `StatelessSeed`). Migration: code that typed it as a `Seed` uses
  `Component`; Genesis's deprecated `Seed` typedef still names the same type.
- Build router observations with Genesis-qualified canonical `Component` and
  `Element` types, leaving Flutter tree types unqualified and unchanged.
- Require `genesis_perception ^0.4.0` and `leonard_flutter ^0.4.1-dev.1`.

## 0.4.0

Promotes `0.4.0-rc.1` to stable.

- **Breaking: requires `leonard_flutter ^0.4.0`** (the `captureScreenshot`
  signature wave). Migration: move the `leonard_flutter` constraint to `^0.4.0`
  and drop the `captureScreenshot` argument. No API changes in this package;
  the effective-route reporting shipped in 0.3.1.

## 0.4.0-rc.1

- Require `leonard_flutter ^0.4.0-rc.1` (the `captureScreenshot` signature wave).
  No API changes in this package; the effective-route reporting shipped in
  0.3.1.

## 0.3.1

- Fix: a navigation success result preserves the requested route AND reports the
  observed post-navigation route read from the shared snapshot, so a redirect is
  visible to the driver. `ok` semantics are unchanged.
- Fix: post-navigation frame observation is capped at 250 ms, and results
  distinguish an observed, an unobserved and a timed-out route snapshot.

## 0.3.0

- Breaking: require `leonard_flutter ^0.3.0`; test support now comes from
  `leonard_flutter_test`, and perception serialization is imported directly
  from `genesis_perception`.

## 0.2.1

- Bump `genesis_perception` to `^0.2.0` (the genesis builder wave). No API
  changes in this package; the perception wire contract is unchanged.

## 0.2.0

- Breaking: requires `leonard_flutter` 0.2.0 (the `ext.leonard.*` namespace
  wave). No API changes in this package.

## 0.1.0

Initial release.
