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
  slug: "a-reply-files-every-fragment-under-its-namespace"
  surfaces:
    - "packages/leonard_contract/lib/src/protocol.dart"
    - "packages/leonard_agent/lib/src/vm_service_client.dart"
    - "packages/leonard_agent/lib/src/multi_host/multi_host_session.dart"
    - "packages/leonard_agent/lib/src/session/observation_puller.dart"
    - "packages/leonard_agent/lib/src/observation/models.dart"
    - "packages/leonard_flutter/lib/src/binding/leonard_binding.dart"
    - "packages/leonard_host/lib/src/exploration_host.dart"
  obsoletes: []
  updates:
    - "adr-0002-perception-migration"
    - "leonard-reads-observations-from-the-genesis-tree-data-renderer"
    - "the-core-reports-route-layers-only"
  obsoleted-by: null
  updated-by:
    - a-reader-names-the-revision-it-starts-from
  bead: "lenny-adppj"
  legacy-id: null
---

# a reply files every fragment under its namespace

Without this entry: A later change would lift the core's fragment out of the document again, teach the agent to read an older reply beside the new one, or let a session start on a host it cannot read.

## Context and Problem Statement

The core's fragment stood at the top of a reply, while every other fragment had a place of its own
under its namespace. So a reader had to know which members of a reply were the core's and which
described the reply. An agent and a host that did not fit each other failed only at the first reply,
with an error that did not say why.

Nico Spencer approved the design this change belongs to on 2026-12-27 with “approved”. On its frame he ruled:
“genesis underwent a refactor to introduce a render tree. the leonard packages need to update to leverage this new tree. don't try to shoehorn anything... let's build leonard the right way and just announce breaking changes.”

## Decision Outcome

**D1. A host files everything it observed in one document, each fragment under the namespace that
owns it.** The core's fragment is one among them. What describes the reply and not the app stands
beside the document: how the wait ended, and the picture. This document is the reply's, and D2 of
`lenny#a-host-keeps-one-observation-tree-mounted`,
“Each namespace has a document of its own.”,
stands: each namespace is still mounted by itself and fails alone.

**D2. This is version 3 of the protocol, and it keeps nothing of version 2.** A second way to read a
reply would have to be kept true with the first.

**D3. An agent refuses a host of another version when the session starts, and says both versions.** A
host that states no version is refused too. With several hosts, one refusal stops the session and
names the host.

**D4. What an agent recorded stays readable.** The observation in a trajectory is the agent's own form
and not the reply, so a new reply does not touch it.

**D5. One clause gives way in each of three entries, and the rest of each stands.**

* In `lenny#adr-0002-perception-migration` it is
  “VM-service contract is a firewall”,
  for the shape of the reply and the version. The call, the manifest, the tool surface and the loop
  behind them stay.
* In `lenny#leonard-reads-observations-from-the-genesis-tree-data-renderer` it is the clause of its D4
  “the wire stays stable”,
  for the same two things. The synchronous build, the migration strategy and its D3 stay, so a fragment
  still carries no root name: the namespace is the name of its member in the document.
* In `lenny#the-core-reports-route-layers-only` it is the first half of its D3,
  “What an older app sent or an older agent recorded stays readable.”,
  the half on what an older app sent, and with it this part of its Confirmation:
  “if a reply that still carries one fails to be read”.
  An older agent's recording stays readable, and the core still reports route layers only.

### Consequences

* Good, because every fragment has one shape and one place, the core's among them.
* Good, because a mismatch between an agent and a host says what it is.
* Bad, because an app and an agent must be upgraded together.

### Confirmation

Falsified if a fragment stands outside the document, if a session starts on a host of another version,
or if a typed observation of an older run fails to be read.
