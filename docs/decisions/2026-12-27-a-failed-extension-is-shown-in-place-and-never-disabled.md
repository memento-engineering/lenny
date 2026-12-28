---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-failed-extension-is-shown-in-place-and-never-disabled"
  surfaces:
    - "packages/leonard_contract/lib/src/observation_tree.dart"
    - "packages/leonard_agent/lib/src/loop_driver/loop_driver.dart"
    - "packages/leonard_agent/lib/src/loop_driver/loop_host.dart"
    - "docs/extension_authoring_guide.md"
  obsoletes: []
  updates:
    - "a-host-keeps-one-observation-tree-mounted"
  obsoleted-by: null
  updated-by: []
  bead: "lenny-3ndpy"
  legacy-id: null
---

# a failed extension is shown in place and never disabled

Without this entry: A later change would leave a failed extension out of the observation again, take its tools away after some number of failures, or throw away the state of the parts that still work.

## Context and Problem Statement

A failed extension looked to the agent like one with nothing to show: its reading was left out and
only the log said why. One failed part cost the extension everything it had mounted. The agent had a
rule that disabled an extension after three failures in a row, and it never fired, because no host
sent the member it counts.

Nico Spencer ruled twice on 2026-12-27. Asked what happens to an extension that keeps failing, he ruled:
“Show it, never disable”

Asked when a failed extension is tried again, he ruled:
“yes, go with the mix and send it back”

The mix is that a whole extension that failed starts fresh at every read, and that when one part failed,
that part shows its error while the rest stays visible and keeps its state.

## Decision Outcome

**D1. A failed extension is shown in its place, with what went wrong.** A reader can then tell it from
one that has nothing to show. The stack stays in the log.

**D2. Nothing disables an extension because its observation failed.** It keeps its tools, and the failure
ends no run. A count of failures would take tools away from an agent that can see the error and act on
it.

**D3. An extension that failed whole is mounted afresh at the next read.** The failure then ends with
its cause, and the state the extension had mounted is lost. Two cases differ. One that never gave a
component is not asked again, and one whose data only cannot be written keeps what it mounted.

**D4. When one part failed, that part shows its error and the rest stays and keeps its state.** The part
is built again when what it watches changes, and the host does not mark it.

**D5. An error that left the earlier reading standing is a failure of the whole extension.** The reader
would otherwise get old data as current.

**D6. Three clauses give way in `lenny#a-host-keeps-one-observation-tree-mounted`.**

* “A namespace that failed is left out whole and logged”: it is shown, and it is still logged.
* “It is mounted fresh at the next read, so the failure ends with its cause, and the state it had mounted is lost with it”: this now holds only for a namespace that failed whole.
* “if a stand-in for a failed build reaches a reply”: this no longer falsifies that entry.

Its D1, D2, D4 and D5 stand, and so does the clause that an earlier reading is never sent as the current
one.

**D7. What an earlier run recorded about a disabled extension stays readable.** A trajectory is the
record of a run that happened.

### Consequences

* Good, because the model sees a failure and can act on it.
* Good, because one failed part costs only itself.
* Bad, because an error that lasts takes room in every prompt.

### Confirmation

Falsified if a failed extension is missing from an observation, if a failure takes an extension's tools
away, if a failed part costs another part its state, or if an earlier reading is sent as the current one.
