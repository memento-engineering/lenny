---
status: accepted
date: 2026-12-27
decision-makers:
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "an-elapsed-time-is-read-from-the-clock-that-stamped-its-start"
  surfaces:
    - "packages/leonard_dio/lib/src/dio_view.dart"
    - "packages/leonard_dio/lib/src/dio_tracker.dart"
  obsoletes: []
  updates:
    - "an-extension-builds-its-perception-once"
  obsoleted-by: null
  updated-by: []
  bead: "lenny-di9no"
  legacy-id: null
---

# an elapsed time is read from the clock that stamped its start

Without this entry: A later change would take the elapsed time of a request from the observation clock, and measure from one clock to another.

## Context and Problem Statement

An extension can be given a clock of its own, and it stamps the start of a request with it. The
observation clock belongs to the host. A time measured from the one to the other is wrong by whatever
the two differ.

The approved design has a request in flight watch the observation clock. Bead lenny-di9no decides
which clock its time is worked out from.

## Decision Outcome

**D1. An elapsed time is worked out from the clock that stamped its start.** Both of its ends are then
read from one clock, and a test that sets that clock sets both.

**D2. The observation clock still says when to build.** What shows such a time watches it, and is built
once for each observation.

**D3. One clause gives way in D2 of `lenny#an-extension-builds-its-perception-once`.** The clause
'What the component reads is state a watcher keeps, or the observation clock.' gives way for an elapsed
time and for nothing else. The rest of that entry stands. Any other value that depends on the moment of
the read still comes from the observation clock.

### Consequences

* Good, because the time shown agrees with the busy signal, which measures with the same clock.
* Bad, because the build of one component reads something other than what the tree gives it.

### Confirmation

Falsified if a component shows an elapsed time whose two ends come from two clocks, or reads a clock of
its own for any other value.
