# Changelog

## Unreleased

- **Breaking:** the diagnostics tree is gone, and a host gives its tree as text.
  The host serves the new `ext.leonard.core.dump_tree`, which answers
  `{"tree": <text>}` with the type, key and element id of each mounted element,
  and `ExplorationHost.dumpTreeJson` gives the same reply. This host never served
  the diagnostics tree, so nothing of it is removed here.
- A reply of get_stable_observation names its revision. A request may name the
  revision its reader holds in `since`. The reply then has that revision as
  `base` and `changes`, a JSON Patch from there, in place of `document`. The
  host holds eight revisions, and answers one it does not hold with the whole
  document.
- **Breaking:** a failed extension is shown in place and never disabled.
  When the whole extension failed, its fragment is
  `{"error": {"message": …, "context": …}}`, and its component is mounted fresh
  at the next observation. When one part of it failed, the part is a member
  `error-<n>` with a `message` and a `context` beside the others, and the rest
  keeps its `State`. Before, the namespace was left out in both cases.
  Migration: where you took an absent namespace for a failure, read `error` in
  its fragment, and put a part that may fail in a component of its own.
- **Breaking:** the host speaks
  protocol version 3. A reply of `get_stable_observation` holds one `document`
  with every fragment under its namespace, in place of `extensions`, and
  nothing else.
  Migration: upgrade the host and the agent together, since an older
  `leonard_agent` cannot read this reply. Where you read a raw reply, read
  `document.<namespace>` in place of `extensions.<namespace>`.
- **Breaking:** an extension builds its perception once, and the host keeps it
  mounted. `buildPerception()` is called one time, and `prepareForObservation()`
  and `isPerceptionIdle()` are gone from `PerceptionExtension`.
  Migration: read state in the component's `build` and not in
  `buildPerception()`; build `const Fragment()` when there is nothing to show;
  watch `ObservationTime` for anything read at the moment of the observation;
  and record a change when it happens.
  A NaN or an infinity in one fragment now costs only that fragment. The whole
  reply used to fail.
- Needs `genesis_tree` 0.7.0-dev.3 or newer.
- **Breaking:** observation trees are built from `genesis_tree` and its data
  renderer; `genesis_perception` is retired and no longer a dependency.
  Migration for an extension author: extend `StatelessComponent` and take a
  `BuildContext` in place of `StatelessPerception` and `PerceptionContext`;
  import `Node` and `Field` from `package:genesis_tree/data.dart`; put a list
  or a map in a `JsonData`, because a `Field` now takes only a scalar; and read
  a component with `ObservationTree` in place of mounting and serializing it by
  hand.
- An extension whose perception holds a value JSON cannot hold, such as a
  `DateTime` in a `JsonData`, shows an error in the place of that value. The
  whole reply used to fail.
- **Breaking:** two fields of one name in a `Node` throw a `StateError`, and
  the extension's fragment is an `error`. The last one used to win.

## 0.2.4

Stable promotion of `0.2.4-dev.1`: the same content, published on the stable rung on Nico's promotion call (2026-10-15), after the Android (Pixel 7a), iOS 26.5 simulator and macOS live suites passed. The prerelease entries below carry the full list.

## 0.2.4-dev.1

- Consume canonical Genesis `Component` and `Element` types while preserving
  synchronous extension builds and existing observation JSON.
- Require `genesis_perception ^0.4.0` and `leonard_contract ^0.3.0-dev.1`.

## 0.2.3

- Fix: `core.handshake` carries `toolDescriptors` — each registered tool's
  description and raw input schema — beside the bare `tools` names, so a driver
  can reject a malformed call before it reaches the device. The response is
  additive and this package's Dart API is unchanged (lenny#123).
- Raise the `leonard_contract` floor to `^0.2.5`, the version that introduces
  `ExtensionRegistry.handshakeManifest`.

## 0.2.2

- Fix: widen `genesis_perception` to `>=0.2.0 <0.4.0`. Published 0.2.1 pinned
  `^0.2.0`, which cannot resolve alongside `leonard_contract` 0.2.2 (which
  requires `genesis_perception ^0.3.0`) — version solving failed outright for any
  consumer taking both. No API changes.
- Raise the `leonard_contract` floor to `^0.2.2`. The declared `^0.2.0` floor was
  unsatisfiable — `leonard_contract` 0.2.0 requires `genesis_perception ^0.1.3`,
  which this package's own `>=0.2.0 <0.4.0` range forbids — so a resolver
  silently held `leonard_contract` back to 0.2.1 instead of taking 0.2.2.

## 0.2.1

- Bump `genesis_perception` to `^0.2.0` (the genesis builder wave). No API
  changes in this package; the perception wire contract is unchanged.

## 0.2.0

- Breaking: VM-service methods now use `ext.leonard.*`. Construct names with
  `kLeonardExtensionPrefix` from `leonard_contract`.
- The default handshake version is `kLeonardProtocolVersion` from
  `leonard_contract`.

## 0.1.1

- `handshakeJson()` now reports a `capabilities` list for parity with the
  Flutter binding's handshake contract. A pure-Dart target has no screenshot,
  so the list is always empty — but it is present rather than absent, so a
  driver sees a uniform shape across hosts.

## 0.1.0

- Initial release: `ExplorationHost` hosts a set of `leonard_contract`
  extensions over the `ext.leonard.*` VM-service surface (handshake,
  `get_stable_observation`, per-tool dispatch) via `dart:developer`, so a
  non-Flutter Dart program can be driven live by `leonard_cli` / `leonard_drive`.

  Pre-1.0 and experimental; APIs may change before 1.0.
