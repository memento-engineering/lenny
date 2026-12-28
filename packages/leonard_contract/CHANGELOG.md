# Changelog

## Unreleased

- **Breaking:** the diagnostics tree is gone, and a host gives its tree as text.
  `ObservationTree.project` is removed, and `ObservationTree.dumpTree` is new. It
  returns the mounted tree as text, with the type, key and element id of each
  element, and builds nothing.
  Migration: take the data from `ObservationTree.read()`, or dump the tree.
- An `ObservationTree` runs no frame between two reads. A change marks what it
  concerns, and the next read builds it once, however often it changed. So a
  failure of a build that is over by the next read is neither shown nor logged.
- An observation names its revision. `ObservationTree.observe` answers a reader
  that names the revision it holds in `since` with the changes from there, as a
  JSON Patch. It returns the new `ObservationReply`, which has the whole
  document too. The tree holds eight revisions, and one it does not hold is
  answered whole. `read()` is as before.
- **Breaking:** a failed extension is shown in place and never disabled.
  When the whole extension failed, its fragment is
  `{"error": {"message": …, "context": …}}`, and its component is mounted fresh
  at the next observation. When one part of it failed, the part is a member
  `error-<n>` with a `message` and a `context` beside the others, and the rest
  keeps its `State`. Before, the namespace was left out in both cases.
  Migration: where you took an absent namespace for a failure, read `error` in
  its fragment, and put a part that may fail in a component of its own.
- **Breaking:** `kLeonardProtocolVersion` is `'3'`. A host of
  protocol version 3 files every fragment under its namespace in one
  `document`, the core's among them, as in
  `{"document": {"core": {…}, "router": {…}}, "stability": {…}}`.
  Migration: upgrade the app and the agent together.
- **Breaking:** an extension builds its perception once, and the host keeps it
  mounted. `buildPerception()` is called one time, and `prepareForObservation()`
  and `isPerceptionIdle()` are gone from `PerceptionExtension`.
  Migration: read state in the component's `build` and not in
  `buildPerception()`; build `const Fragment()` when there is nothing to show;
  watch `ObservationTime` for anything read at the moment of the observation;
  and record a change when it happens.
  `ObservationTree`, `ObservationClock` and `ObservationTime` are added.
  `PerceptionReader` is gone: read a component through an `ObservationTree`.
- **Breaking:** `RouteSnapshot.arguments` is now `Object?` (was
  `Map<String, Object?>?`). It holds the top route's arguments as data, which
  may be a scalar, an enum, a list or a map.
  Migration: test for a map before reading it as one.
- Needs `genesis_tree` 0.7.0-dev.3 or newer.
- **Breaking:** observation trees are built from `genesis_tree` and its data
  renderer; `genesis_perception` is retired and no longer a dependency.
  Migration for an extension author: extend `StatelessComponent` and take a
  `BuildContext` in place of `StatelessPerception` and `PerceptionContext`;
  import `Node` and `Field` from `package:genesis_tree/data.dart`; put a list
  or a map in a `JsonData`, because a `Field` now takes only a scalar; and read
  a component with `ObservationTree` in place of mounting and serializing it by
  hand.
- **Breaking:** two fields of one name in a `Node` throw a `StateError` when
  the tree is read. The last one used to win.

## 0.3.0

Stable promotion of `0.3.0-dev.1`: the same content, published on the stable rung on Nico's promotion call (2026-10-15), after the Android (Pixel 7a), iOS 26.5 simulator and macOS live suites passed. The prerelease entries below carry the full list.

## 0.3.0-dev.1

- **Breaking:** `PerceptionExtension.buildPerception()` now returns the
  canonical Genesis `Component` (was `Seed`), and the package requires the
  breaking `genesis_perception` 0.4 line. Migration: override
  `Component buildPerception()`; an override still spelled `Seed` keeps
  compiling through Genesis's deprecated typedef. Genesis's deprecated `Seed` typedef remains an
  identity-preserving compatibility bridge for existing extension overrides.
- Require `genesis_perception ^0.4.0`.

## 0.2.5

- Added: `ExtensionRegistry.handshakeManifest` — the schema-bearing manifest
  carrying each registered tool's device-owned description and raw input schema
  alongside the legacy bare-name list. `manifest` stays the names-only view and
  is unchanged, so every existing caller is unaffected (lenny#123).

## 0.2.4

- Added: tool dispatch carries a per-tool `carryForward` opt-in, so a tool's successful result is staged into the next turn only when the tool asks for it (`core.recall` does; `inspect_widget` and every other tool do not). Additive — existing dispatch call sites are unchanged (lenny#116).

## 0.2.3

- Registry strike handling is one directly testable counter instead of parallel
  failure and disable maps: `ExtensionRegistry` derives both its tripping and
  its diagnostic thresholds from a single policy. Internal only — the counter is
  not exported and `ExtensionRegistry`'s surface is unchanged.

## 0.2.2

- Bump `genesis_perception` to `^0.3.0` (genesis_tree 0.3.0, InheritedModelSeed).
  No API changes in this package; the perception wire contract is unchanged.
  Retires the `genesis_perception: ^0.3.0` dependency override every hosted
  consumer on genesis_tree 0.3.0 had to carry (the_grid, power_station).

## 0.2.1

- Bump `genesis_perception` to `^0.2.0` (the genesis builder wave). No API
  changes in this package; the perception wire contract is unchanged.

## 0.2.0

- Breaking: VM-service methods now use `ext.leonard.*`. Construct names with
  `kLeonardExtensionPrefix` from `leonard_contract`.
- The handshake version is `kLeonardProtocolVersion` from `leonard_contract`.

## 0.1.0

- Initial release: the pure-Dart extension contract extracted from
  `leonard_flutter`. `LeonardExtension` / `LeonardTool`, the
  `PerceptionExtension` mixin, `ExtensionRegistry`, and the
  `dispatchToolToEnvelope` / `decodeServiceExtensionParams` VM-service dispatch
  helpers — Flutter-free, so a Flutter binding and a non-Flutter host share one
  contract.

  Pre-1.0 and experimental; APIs may change before 1.0.
