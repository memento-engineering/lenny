---
status: accepted
date: 2026-12-28
decision-makers:
  - 'Nico Spencer'
  - 'agent'
consulted: []
informed: []
register:
  spec: 1
  slug: the-observation-tree-runs-no-frame-between-reads
  surfaces:
    - 'packages/leonard_contract/lib/src/observation_tree.dart'
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: lenny-l8sdr
  legacy-id: null
---

# the observation tree runs no frame between reads

Without this entry: A later change would have the tree build for every change in the app again, or take a failure that nobody was shown for a defect.

## Context and Problem Statement

The mounted tree built and painted after every change in the app, and nobody read those paints: an
observation is read once for each turn of an agent. A paint costs as much as the list it touches is
long, so an app that changes one item of a long list many times a second paid for each change.

The cost is small for a small change. A frame for one changed field in one document, with a list of
2,000 nodes mounted and unchanged in another, took 0.002 ms on genesis main at `7898c87`.

Nico Spencer approved the design this change belongs to on 2026-12-27 with “approved”. It has lenny
disable frames and pump for each observation, “so the tree does no work between reads”. What follows
from that for a failure, in D2 and D3, the agent decided.

## Decision Outcome

**D1. The observation tree runs with frames disabled, and each observation runs one.** A change between
two reads marks what it concerns and builds nothing. The mount still paints once. A host is given no
switch for it, because no reader of an observation needs a frame between two reads.

**D2. A failure that starts after one read and is over before the next goes unseen.** It is never
built, so nothing is logged, the extension keeps its state and the reply shows no change for it. It
would have been a failure of building the observation and not one of the app, and no reader gets a
wrong value from it.

**D3. A failure that still holds at the read is shown and logged.** So every rule of
`lenny#a-failed-extension-is-shown-in-place-and-never-disabled` stands for each failure a read meets.

**D4. Nothing waits for a frame of this tree.** `lenny#adr-0001-declarative-perception-framework` warns
of a wait for the app to settle that stalls because no frame comes. That wait looks at the app and its
extensions, and never asks this tree whether it has work left.

### Consequences

* Good, because the app under test pays for an observation only when one is read.
* Good, because many changes between two reads cost one build.
* Bad, because an extension that fails now and then, and never at a read, leaves no trace in the log.

### Confirmation

Falsified if a change with no read after it builds anything, or if a failure that holds at a read is
missing from the reply or from the log. The question reopens if a reader needs to be told of a change
before it asks, or if the wait for the app to settle comes to depend on this tree.
