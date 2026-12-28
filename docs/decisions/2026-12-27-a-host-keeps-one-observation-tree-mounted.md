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
  slug: "a-host-keeps-one-observation-tree-mounted"
  surfaces:
    - "packages/leonard_contract/lib/src/observation_tree.dart"
    - "packages/leonard_flutter/lib/src/binding/leonard_binding.dart"
    - "packages/leonard_host/lib/src/exploration_host.dart"
  obsoletes: []
  updates:
    - "leonard-reads-observations-from-the-genesis-tree-data-renderer"
  obsoleted-by: null
  updated-by:
    - a-failed-extension-is-shown-in-place-and-never-disabled
  bead: "lenny-fokh1"
  legacy-id: null
---

# a host keeps one observation tree mounted

Without this entry: A later change would mount a tree for each request again, send a failed extension's earlier fragment as the current one, or answer with an observation that holds no screen.

## Context and Problem Statement

A host mounted, read and took down a tree for every perception at every observation. Nothing an
extension mounted lasted, so a component could keep no state from one observation to the next, and
the change tracking of genesis's render tree had nothing to compare with.
`lenny#leonard-reads-observations-from-the-genesis-tree-data-renderer` asked for exactly that in its D2.

Nico Spencer approved the design this change belongs to on 2026-12-27 with “approved”. On its frame he ruled:
“genesis underwent a refactor to introduce a render tree. the leonard packages need to update to leverage this new tree. don't try to shoehorn anything... let's build leonard the right way and just announce breaking changes.”

## Decision Outcome

**D1. A host mounts one observation tree and keeps it.** It mounts the tree when its extensions are
ready and keeps it until it stops. A host that has no stop keeps it for the life of the process.

**D2. Each namespace has a document of its own.** One failure then costs one namespace and never the
observation.

**D3. A namespace that failed is left out whole and logged.** Its earlier reading is never sent as the
current one, because a reader could not tell the two apart. It is mounted fresh at the next read, so
the failure ends with its cause, and the state it had mounted is lost with it.

**D4. One place turns components into data for both hosts.** A second path could disagree with the
first about the same component.

**D5. A host with a screen sends no observation without one.** When its core shows no screen, the
request fails. This upholds D3 of `lenny#the-app-sends-an-observation-whole-and-the-agent-cuts-it`, by
which the agent leaves a reply with no screen uncut: such a reply from a host with a screen would
reach the model at its full size.

**D6. Two sentences give way in D2 of `lenny#leonard-reads-observations-from-the-genesis-tree-data-renderer`.**

* “`PerceptionReader` is the one place that turns a component into a fragment or into a diagnostics tree.”
* “It takes each tree down before it returns, so nothing an extension mounts outlives the request.”

Its D1 and D3 stand.

### Consequences

* Good, because a component keeps its state between observations, and only what changed is built again.
* Good, because both hosts treat a failure alike.
* Bad, because what an extension mounts now stays in memory for as long as the host runs.

### Confirmation

Falsified if a namespace that did not fail loses its state between two reads, if a stand-in for a
failed build reaches a reply, or if a Flutter host answers with an observation that holds no screen.
