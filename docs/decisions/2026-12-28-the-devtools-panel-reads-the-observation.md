---
status: accepted
date: 2026-12-28
decision-makers:
  - "Nico Spencer"
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "the-devtools-panel-reads-the-observation"
  surfaces:
    - "packages/leonard_devtools/lib/main.dart"
    - "packages/leonard_devtools/lib/src/observation/**"
    - "packages/leonard_contract/lib/src/observation_tree.dart"
    - "packages/leonard_flutter/lib/src/binding/leonard_binding.dart"
    - "packages/leonard_host/lib/src/exploration_host.dart"
  obsoletes: []
  updates:
    - "the-app-sends-an-observation-whole-and-the-agent-cuts-it"
    - "adr-0001-declarative-perception-framework"
  obsoleted-by: null
  updated-by: []
  bead: "lenny-e097a"
  legacy-id: null
---

# the DevTools panel reads the observation

Without this entry: A later change would give the panel a tree, a budget or a contract of its own again, or let one failed refresh cost a person their place.

## Context and Problem Statement

The DevTools panel read a second tree. The Flutter host made it from the observation for the panel
alone, under a contract of its own, and cut it by a budget of its own. So a person in DevTools saw
something other than what the agent saw, and lost their place at each refresh.

Nico Spencer, asked what the panel reads, ruled on 2026-12-27:
“Read the observation”.

## Decision Outcome

**D1. The DevTools panel reads the observation, as one more reader.** It asks for what changed, and it
does not wait for the app to settle. A person then sees what the host sends the agent, whole.

**D2. There is no diagnostics contract.** No host serves a second tree made for a person, because it
could disagree with the first.

**D3. A person who needs what the observation leaves out asks the host for a dump of its tree.** That
is text to read, and no program reads it. It shows the tree as the last observation left it, and it
builds nothing.

**D4. The panel knows a node by its path.** The observation carries no ids of elements. A place in a
list is a position, so what takes the place of an item that left takes its selection too.

**D5. A refresh that fails costs a person nothing they had on screen.** The last document is still what
the app said, so it stays, with the error beside it. The panel does not try again by itself.

**D6. One clause gives way in each of two entries, and the rest of each stands.**

* In D5 of `lenny#the-app-sends-an-observation-whole-and-the-agent-cuts-it` it is
  “The diagnostics tree keeps its budget in the app.”
  The tree is gone and its budget with it, and the panel gets the observation whole.
* In Decided 2 of `lenny#adr-0001-declarative-perception-framework` it is
  “Inspectability via an on-demand diagnostics projection”.
  A person in DevTools is still served on demand, by the panel that reads the observation and by the
  dump of the tree. Identity still lives on the element tree.

### Consequences

* Good, because the person and the agent see one thing.
* Good, because one contract is left to keep.
* Bad, because the panel shows no ids, types or keys. They now take a call by hand.
* Bad, because an older panel cannot read a newer host.

### Confirmation

Falsified if a host serves a tree for the panel beside the observation, if the panel shows an
observation cut by a budget, or if a failed refresh changes what is on screen beyond showing the
error.
