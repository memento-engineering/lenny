---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "leonard-reads-observations-from-the-genesis-tree-data-renderer"
  surfaces:
    - "packages/*/pubspec.yaml"
    - "packages/*/example/*/pubspec.yaml"
    - "packages/leonard_contract/lib/src/observation_tree.dart"
    - "packages/leonard_flutter/lib/src/binding/leonard_binding.dart"
    - "packages/leonard_host/lib/src/exploration_host.dart"
  obsoletes: []
  updates:
    - "adr-0002-perception-migration"
  obsoleted-by: null
  updated-by:
    - a-host-keeps-one-observation-tree-mounted
    - the-app-sends-an-observation-whole-and-the-agent-cuts-it
    - the-core-reports-route-layers-only
    - a-reply-files-every-fragment-under-its-namespace
  bead: "lenny-yoh91"
  legacy-id: null
---

# leonard reads observations from the genesis_tree data renderer

Without this entry: A later change would add the retired genesis_perception back, read a component without PerceptionReader, or wrap a fragment in its root name.

## Context and Problem Statement

`lenny#adr-0002-perception-migration` records, in its addendum of 2026-06-14, that lenny builds its
observations on the `genesis_perception` package. On 2026-12-25 Nico Spencer ruled
"retire genesis_perception". The shapes lenny used from it now live in genesis's tree package, next
to a renderer that turns a tree into data.

## Decision Outcome

**D1. lenny's edge to genesis is `genesis_tree` and its data renderer.** It takes the place of the
retired package and of the import path the addendum recorded. The two libraries lenny imports are
`package:genesis_tree/genesis_tree.dart` and `package:genesis_tree/data.dart`. No lenny package
depends on the retired one again.

**D2. `PerceptionReader` is the one place that turns a component into a fragment or into a
diagnostics tree.** Both hosts use it. A second path could disagree with the first about the same
component. It takes each tree down before it returns, so nothing an extension mounts outlives the
request.

**D3. A fragment carries no root name.** The host already files each fragment under its extension's
namespace, so a root name would say the same thing twice, and older agents do not expect one.

**D4. The rest of the updated entry stands.** The build stays synchronous, the wire stays stable,
and the migration strategy holds.

### Consequences

* Good, because one package carries both the tree and its rendering, and both hosts treat a bad
  value alike: it costs only the extension that sent it.
* Bad, because a large observation takes several times longer to read, about 3 ms for 300 semantics
  records where it took under 1 ms.

### Confirmation

Falsified if a lenny package depends on `genesis_perception`, if a host turns a component into data
without the reader, or if a fragment arrives with its root name around it.
