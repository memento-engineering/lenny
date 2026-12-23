---
status: accepted
date: 2026-12-23
decision-makers:
  - 'agent'
consulted: []
informed: []
register:
  spec: 1
  slug: lenny-keeps-flutters-bundled-material-library
  surfaces:
    - 'packages/leonard_devtools/**'
    - 'packages/leonard_flutter/**'
    - 'packages/leonard_router/test/**'
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: lenny-9t7gl
  legacy-id: null
---

# lenny keeps Flutter's bundled Material library

## Context and Problem Statement

Flutter 3.50.3 deprecates the Material library it bundles and names a separate package in its place.
The panel, the example apps, the semantics auditor and many widget tests import the bundled one, so
the analyzer reports each of those imports.

## Decision Outcome

**D1. lenny stays on the bundled Material library until a change of its own moves it.** Moving the
SDK pin does not move the library. The panel is drawn inside a DevTools shell that themes it from
the bundled library, and the auditor has to recognise the widgets consumer apps are built from.

**D2. The deprecation is silenced at each import and nowhere wider.** An option for a whole package
would also hide the next deprecation, which may be one lenny has to act on.

### Consequences

* Good, because the pin moves without a new dependency or a change of behaviour.
* Bad, because Flutter can remove the bundled library, and lenny must have moved by then.

### Confirmation

Falsified if a package of this repository imports both Material libraries, or if an analysis option
turns the deprecation diagnostic off.
