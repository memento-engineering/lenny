---
status: accepted
date: 2026-12-23
decision-makers:
  - 'Nico Spencer'
consulted: []
informed: []
register:
  spec: 1
  slug: lenny-moves-its-sdk-pin-to-flutter-3-50-3
  surfaces:
    - '.fvmrc'
    - '.github/workflows/ci.yaml'
    - '.github/workflows/panel-bundle.yaml'
    - '.github/workflows/publish.yml'
    - 'packages/leonard_flutter/extension/devtools/build/**'
  obsoletes: []
  updates:
    - lenny-pins-its-sdk-with-fvm-and-ci-runs-the-same-dart
  obsoleted-by: null
  updated-by: []
  bead: lenny-9t7gl
  legacy-id: null
---

# lenny moves its SDK pin to Flutter 3.50.3

## Context and Problem Statement

lenny pinned Flutter 3.44.8, whose Dart is 3.12.2, because it already ran on it. Under Dart 3.12 a
Dart program killed on macOS while it starts a child leaves that child stuck for good, and from
Dart 3.14.0 it does not (grid#grid-pins-its-sdk-with-fvm-and-ci-runs-the-same-dart). On 2026-12-23
Nico Spencer ruled that the repositories move to the Flutter grid and lunar run on, one at a time.

## Decision Outcome

**D1. lenny's pin names Flutter 3.50.3, whose Dart is 3.14.3.** It is the version grid and lunar
already run on, and it ends the stuck child processes.

**D2. The committed DevTools panel bundle moves with the pin.** A change that moves the pin rebuilds
the bundle with the new Flutter in the same change, because the bundle is compiled by the SDK that
CI names and carries that engine's revision. The bundle is only ever the build script's output.

This updates `lenny#lenny-pins-its-sdk-with-fvm-and-ci-runs-the-same-dart` on the version its D1
names, and adds the bundle to what its D2 moves with the pin. Its D3 stands: no sdk floor is raised.

### Consequences

* Good, because lenny, grid and lunar build on one SDK.
* Bad, because a host without Flutter 3.50.3 under fvm cannot build lenny on the pin until its
  operator installs it.
* Bad, because every later move of the pin needs a web build, which the repository's gate leaves out
  and only the pull request's own workflow checks.

### Confirmation

Falsified if a change moves the pin and leaves the committed bundle built by the earlier Flutter, or
if a CI step names an SDK other than the pin's.
