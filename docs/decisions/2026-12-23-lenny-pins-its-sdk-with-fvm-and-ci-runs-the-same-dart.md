---
status: accepted
date: 2026-12-23
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "lenny-pins-its-sdk-with-fvm-and-ci-runs-the-same-dart"
  surfaces:
    - ".fvmrc"
    - ".github/workflows/ci.yaml"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by:
    - lenny-moves-its-sdk-pin-to-flutter-3-50-3
  bead: "lenny-outde"
  legacy-id: null
---

# lenny pins its SDK with fvm and CI runs the same Dart

## Context and Problem Statement

Nothing in lenny pinned the SDK a host builds it with, so each host built it on whatever Dart and
Flutter came first on its PATH. CI named Flutter 3.44.8, whose Dart is 3.12.2, in every job that
named a version but one, which ran on the stable Dart of the day. A host whose first Dart and
first Flutter belong to two Flutters breaks package resolution, as butane_flutter's gate did on
2026-12-23.

On 2026-12-21 Nico Spencer ruled that the repositories pin their SDK with fvm
(grid#grid-pins-its-sdk-with-fvm-and-ci-runs-the-same-dart). On 2026-12-23 Nico Spencer ruled
that lenny pins the version it runs on today before any upgrade.

## Decision Outcome

**D1. lenny pins its SDK with fvm.** The pin stands at the repository root and names Flutter
3.44.8, whose Dart is 3.12.2, because that is the version lenny already runs on and a pin that
upgrades nothing changes no code.

**D2. CI runs the SDK of the pin.** Every CI step that names an SDK version names the pinned
Flutter or its Dart. A change that moves the pin moves CI's version and the tree's format with it,
because a tree formatted by one Dart can fail another's format check.

**D3. The sdk floors do not follow the pin.** A package's sdk constraint says what the package
needs, and the pin says what it is built with, so moving the pin is no reason to raise a floor.

This amends no entry. A station builds and validates lenny on the pin from this change on, under
grid#a-substations-build-and-validation-plans-run-on-the-dart-sdk-its-fvmrc-pins.

### Consequences

* Good, because the station, CI and a developer's host run lenny on one SDK.
* Bad, because a host without Flutter 3.44.8 installed under fvm cannot build lenny on the pin
  until its operator installs it.
* Bad, because the version stands in the pin and in the workflows, and no check compares the two.

### Confirmation

Falsified if a CI step names an SDK version other than the pin's, or if a change moves the pin
and leaves CI's version or the tree's format behind.
