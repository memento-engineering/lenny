---
status: accepted
date: 2026-12-27
decision-makers:
  - 'Nico Spencer'
  - 'agent'
consulted: []
informed: []
register:
  spec: 1
  slug: a-native-element-equals-another-when-the-agent-is-shown-the-same
  surfaces:
    - 'packages/leonard_native/lib/src/native_perception.dart'
    - 'packages/leonard_native/lib/src/native_snapshot.dart'
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: lenny-kx7zl
  legacy-id: null
---

# A native element equals another when the agent is shown the same

## Context and Problem Statement

The native channel built its whole list of elements for every observation, also when the screen
had not changed. To keep what did not change, it has to say when two elements are the same, and
which element of a new snapshot stands for which of the last one.

Nico Spencer approved the design this change belongs to on 2026-12-27.

## Decision Outcome

**D1. One component shows the native channel, and it finds the snapshot above it.**
A second one that is handed a snapshot would be another way to build the same fragment, and the
package itself would not use it. The break is announced and not hidden behind an old form.

**D2. Two elements are equal when what the agent is shown of them is equal.**
What an element carries for Dart code alone does not count. An element whose derived path moved
looks the same to the agent, and building it again would report a change nobody can see.

**D3. An element is known by its place in the snapshot.**
The platforms give no identity that lasts, so an element that joins near the top makes those
after it read as changed. Keeping equal elements is what the list is keyed for. Following an
element that moved is not.

### Consequences

* Good, because a screen that did not change costs no build.
* Bad, because Dart code that compares two elements is not told that a member meant for it alone
  differs, and must compare that member itself.

### Confirmation

Falsified if an element that shows the agent the same is built again, or if two elements that show
the agent something else are equal. D3 reopens if a platform gives an identity that lasts from one
snapshot to the next.
