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
  slug: "an-extension-builds-its-perception-once"
  surfaces:
    - "packages/leonard_contract/lib/src/perception_extension.dart"
    - "packages/leonard_flutter/lib/src/observation/core_perception.dart"
    - "docs/extension_authoring_guide.md"
    - "AGENTS.md"
  obsoletes: []
  updates:
    - "adr-0001-declarative-perception-framework"
  obsoleted-by: null
  updated-by:
    - "an-elapsed-time-is-read-from-the-clock-that-stamped-its-start"
    - "the-router-reads-the-route-when-its-observers-report-a-change"
  bead: "lenny-fokh1"
  legacy-id: null
---

# an extension builds its perception once

Without this entry: A later change would ask an extension for a new component at every observation, or put a hook or a flag back beside the component.

## Context and Problem Statement

An extension was asked for a new perception at every observation. Two hooks ran before it: one to
publish what had been buffered, and one to say that there was nothing to show. The state an extension
read was so tied to the moment it was asked, and what it said about itself stood in two places.
`lenny#adr-0001-declarative-perception-framework` had also ruled out keeping a render tree, at a time
when genesis had none.

Nico Spencer approved the design this change belongs to on 2026-12-27 with “approved”. On its frame he ruled:
“genesis underwent a refactor to introduce a render tree. the leonard packages need to update to leverage this new tree. don't try to shoehorn anything... let's build leonard the right way and just announce breaking changes.”

## Decision Outcome

**D1. An extension hands its host one component, once.** The host keeps it mounted and reads it at each
observation.

**D2. What the component reads is state a watcher keeps, or the observation clock.** The build stays
synchronous and only reads. A change is recorded when it happens and never saved up for the moment of
an observation.

**D3. An extension with nothing to show shows nothing.** No flag says so beside it, because a flag and
a component can disagree.

**D4. The render tree is kept from one request to the next.** So is the copy of it that genesis's
change painter holds. What did not change is then not built or painted again.

**D5. One clause gives way in Decided 2 of `lenny#adr-0001-declarative-perception-framework`.**
The clause 'no retained third tree' gives way. The owner ruled that the packages leverage the render
tree, and a tree that is taken down after each request cannot be leveraged. With it goes the row of
that entry's table “The two trees (not three)” that rejects a retained `RenderObject`. The other half
of Decided 2 stands: identity still lives on the element tree.

### Consequences

* Good, because an extension states what it shows in one place.
* Good, because a component can hold state of its own that lasts from one observation to the next.
* Bad, because every extension written against the two hooks must change.
* Bad, because state read when the component is handed over, and not in its build, is shown unchanged
  at every observation, and nothing reports the mistake.

### Confirmation

Falsified if a host calls for a component twice without a restart, or if a build has to wait.
