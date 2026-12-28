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
  slug: "the-app-sends-an-observation-whole-and-the-agent-cuts-it"
  surfaces:
    - "packages/leonard_agent/lib/src/observation/observation_cut.dart"
    - "packages/leonard_agent/lib/src/session/observation_puller.dart"
    - "packages/leonard_flutter/lib/src/binding/leonard_binding.dart"
    - "packages/leonard_flutter/lib/src/observation/observation_request.dart"
  obsoletes: []
  updates:
    - adr-0001-declarative-perception-framework
    - adr-0002-perception-migration
    - leonard-reads-observations-from-the-genesis-tree-data-renderer
  obsoleted-by: null
  updated-by:
    - the-agent-holds-each-hosts-last-document-whole
    - the-devtools-panel-reads-the-observation
  bead: "lenny-aiz3w"
  legacy-id: null
---

# the app sends an observation whole and the agent cuts it

Without this entry: A later change would cut an observation in the app again, let a request ask for a part of one, or read a reply above the agent's cut.

## Context and Problem Statement

The app cut every observation to a byte budget before it sent it, and a request could ask for
another budget or for a part of the errors. The design this change belongs to keeps one tree
mounted in the app and sends what changed in it.

Nico Spencer asked:
“Do we need cutting if we're going to be properly maintaining the tree and getting changes painted from it?”.
Told that only the prompt still needs a limit, he ruled on 2026-12-27:
“Agent keeps the cut for now”.
On the frame of the design he said:
“let's build leonard the right way and just announce breaking changes”.

## Decision Outcome

**D1. The app never cuts an observation, and no request can ask for a part of one.** A tree that is
kept mounted and sent as changes cannot hold a cut list. Two readers with two budgets would disagree
about what the document is.

**D2. The agent cuts what it hands on.** It does so once for each host, and before anything but a raw
probe reads the reply. The diff, the prompt and the trajectory then all hold the same observation.

**D3. A reply that holds no screen is not cut.** It never was: only a host without a screen sends one.

**D4. A raw probe is whole.** It is the record of what the app sent, and the one reader that D2
excepts.

**D5. One clause gives way in each of three entries, and the rest of each stands.**

* In `lenny#adr-0001-declarative-perception-framework` it is the Lifecycle step
  “emit Observation JSON under token budget”,
  so far as the app does this for an observation. The budget is now the agent's. The diagnostics tree
  keeps its budget in the app.
* In `lenny#adr-0002-perception-migration` it is the clause that keeps the wire as it is:
  “VM-service contract is a firewall”.
  A reply is no longer cut, and a request can no longer ask for a part of one.
* In `lenny#leonard-reads-observations-from-the-genesis-tree-data-renderer` it is the clause of its D4
  “the wire stays stable”,
  for the same reason.

### Consequences

* Good, because one side decides what the model sees.
* Bad, because a large screen crosses the wire whole on every turn.
* Bad, because an older agent hands a newer app's whole observation to its model, and a newer agent
  cannot raise the budget of an older app.

The question reopens when the agent is sent changes in place of whole observations. Budgets, parameter
names and member names stay in the code.

### Confirmation

Falsified if an observation leaves the app with a mark of a cut in it, or if anything but a raw probe
reads a Flutter host's reply uncut above the pull of an agent that carries this change.
