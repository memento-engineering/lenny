# Changelog

## Unreleased

- **Breaking:** `LeonardProviderObserver.recentChanges()` is removed. The
  observer keeps the live providers and the recent changes in a notifier that
  the extension's component watches, so an observation before which no provider
  changed builds nothing. The fragment is the same.
  Migration: read the changes from `recent_state_changes` in the observation.
- **Breaking:** an extension builds its perception once, and the host keeps it
  mounted. `buildPerception()` is called one time, and `prepareForObservation()`
  and `isPerceptionIdle()` are gone from `PerceptionExtension`.
  Migration: read state in the component's `build` and not in
  `buildPerception()`; build `const Fragment()` when there is nothing to show;
  watch `ObservationTime` for anything read at the moment of the observation;
  and record a change when it happens.
  `LeonardProviderObserver.flushPendingAt` is gone: the observer records a
  provider change when the container reports it.
- Needs `genesis_tree` 0.7.0-dev.3 or newer.
- **Breaking:** observation trees are built from `genesis_tree` and its data
  renderer; `genesis_perception` is retired and no longer a dependency.
  Migration for an extension author: extend `StatelessComponent` and take a
  `BuildContext` in place of `StatelessPerception` and `PerceptionContext`;
  import `Node` and `Field` from `package:genesis_tree/data.dart`; put a list
  or a map in a `JsonData`, because a `Field` now takes only a scalar; and read
  a component with `ObservationTree` in place of mounting and serializing it by
  hand.

## 0.4.1

Stable promotion of `0.4.1-dev.1`: the same content, published on the stable rung on Nico's promotion call (2026-10-15), after the Android (Pixel 7a), iOS 26.5 simulator and macOS live suites passed. The prerelease entries below carry the full list.

## 0.4.1-dev.1

- Build Riverpod observations with canonical Genesis `Component` types while
  retaining `prepareForObservation()` as the pending-change drain seam.
- Require `genesis_perception ^0.4.0` and `leonard_flutter ^0.4.1-dev.1`.

## 0.4.0

Promotes `0.4.0-rc.1` to stable.

- **Breaking: requires `leonard_flutter ^0.4.0`** (the `captureScreenshot`
  signature wave). Migration: move the `leonard_flutter` constraint to `^0.4.0`
  and drop the `captureScreenshot` argument. No API changes in this package.

## 0.4.0-rc.1

- Require `leonard_flutter ^0.4.0-rc.1` (the `captureScreenshot` signature wave).
  No API changes in this package.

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
