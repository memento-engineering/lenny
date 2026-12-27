---
status: accepted
date: 2026-12-27
decision-makers:
  - 'Nico Spencer'
consulted: []
informed: []
register:
  spec: 1
  slug: the-observation-diff-leaves-out-an-unchanged-extension
  surfaces:
    - 'packages/leonard_agent/lib/src/observation/observation_differ.dart'
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: lenny-dtg3v
  legacy-id: null
---

# The observation diff leaves out an unchanged extension

## Context and Problem Statement

Each turn's prompt carries the whole observation and a diff that the model is told is what
changed. The diff held an entry for every extension present in both observations, so an
extension that did not change could stand in the turn three times and read as changed.

## Decision Outcome

**D1. An extension whose data did not change is absent from the diff.** Absence is the
statement that nothing changed, and no marker takes the entry's place. The core part of the
diff already says nothing about what stayed the same, and a marker would cost tokens on every
turn to repeat what the observation shows.

**D2. Only what the app showed counts as a change.** How an extension asks to be diffed is not
something the app showed, so a change of that alone is not reported. An extension that joined
or left is reported even when it had nothing to show.

### Consequences

* Good, because the model pays for an unchanged extension once a turn, and the diff is what the
  prompt says it is.
* Bad, because a reader of a diff alone cannot tell an unchanged extension from one that was
  never there, and must look at the observation.

### Confirmation

Falsified if a diff names an extension whose data is the same in both observations. The
question reopens if the model is ever sent changes in place of a full observation.
