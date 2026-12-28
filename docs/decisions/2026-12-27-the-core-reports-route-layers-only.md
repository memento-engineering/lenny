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
  slug: "the-core-reports-route-layers-only"
  surfaces:
    - "packages/leonard_flutter/lib/src/observation/core_fragment.dart"
    - "packages/leonard_flutter/lib/src/observation/core_perception.dart"
    - "packages/leonard_agent/lib/src/observation/models.dart"
    - "packages/leonard_agent/lib/src/observation/diff_models.dart"
    - "packages/leonard_agent/lib/src/observation/observation_differ.dart"
    - "packages/leonard_agent/lib/src/prompt/default_agents_md.dart"
    - "packages/leonard_cli/templates/AGENTS.md"
  obsoletes: []
  updates:
    - "core-reports-route-layers-from-semantics"
    - "adr-0002-perception-migration"
    - "leonard-reads-observations-from-the-genesis-tree-data-renderer"
  obsoleted-by: null
  updated-by:
    - a-reply-files-every-fragment-under-its-namespace
  bead: "lenny-3pjxq"
  legacy-id: null
---

# the core reports route layers only

Without this entry: A later change would put a route stack back beside the layers, or keep one for older agents.

## Context and Problem Statement

The core observation carried two descriptions of where the app is: the route layers, read from
semantics, and an older route stack, deprecated and kept for older agents. The design this change
belongs to drops the older one. It says:
“The deprecated `routes` list is removed.”

Nico Spencer approved that design on 2026-12-27 with “approved”. On its frame he ruled:
“genesis underwent a refactor to introduce a render tree. the leonard packages need to update to leverage this new tree. don't try to shoehorn anything... let's build leonard the right way and just announce breaking changes.”

## Decision Outcome

**D1. The core has one description of where the app is, the route layers.** No route stack stands
beside it in the observation, in the diff or in what the model is told. Two descriptions can disagree,
and the older one was empty under a dialog.

**D2. Nothing is kept for an older agent.** It reads an empty route stack from a newer app, and the
change is announced as breaking.

**D3. What an older app sent or an older agent recorded stays readable.** The agent passes over the
stack and never turns it into layers, because a name in a stack does not say what was on screen.

**D4. The settle still looks at the navigator to learn that a route changed.** That look never leaves
the app, so it is no description of where the app is.

**D5. One clause gives way in each of three entries, and the rest of each stands.**

* In `lenny#core-reports-route-layers-from-semantics` it is the clause that keeps the stack, with the
  two versions it names:
  “`routes` / `routeStack` stays, unchanged and deprecated, for five minor releases of the owning packages”.
* In `lenny#adr-0002-perception-migration` it is the clause that keeps the wire as it is:
  “VM-service contract is a firewall”,
  so far as it keeps this member.
* In `lenny#leonard-reads-observations-from-the-genesis-tree-data-renderer` it is the clause of its D4
  “the wire stays stable”,
  for the same reason.

### Consequences

* Good, because the model reads one account of the screen.
* Bad, because an app that relied on route names in the core must install a navigation extension.

### Confirmation

Falsified if a core observation, its diff or the default prompt carries a route stack, or if a reply
that still carries one fails to be read.
