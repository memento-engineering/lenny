---
status: accepted
date: 2026-12-27
decision-makers:
  - 'Nico Spencer'
consulted: []
informed: []
register:
  spec: 1
  slug: a-route-argument-that-is-not-data-is-shown-by-its-type-name
  surfaces:
    - 'packages/leonard_router/lib/src/route_arguments.dart'
    - 'packages/leonard_router/lib/src/router_extension.dart'
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: lenny-rkrtx
  legacy-id: null
---

# A route argument that is not data is shown by its type name

## Context and Problem Statement

An app may push a route with an argument of any type. The router dropped every argument that was
not a map, so an agent could not tell that the route had one. A map was shown as it was, and one
value in it that JSON cannot hold cost the agent the route's name and stack too.

## Decision Outcome

**D1. The router turns a route's arguments into data itself, where it reads the route.**
The data renderer keeps refusing what it cannot hold, so every other author still learns of a
value they must convert.

**D2. A value that is not data is shown by its type name in angle brackets.**
It is never shown by its own text form: that text can be long, and it is the app's own code, which
may throw.

**D3. A value that fails while it is read costs only itself.**
Its type name stands in its place, and neither the rest of the fragment nor a navigation that
succeeded is lost with it.

**D4. An enum that can say what it is as data is shown by that, and any other by its name.**
An enum that was shown before this is shown the same way after it.

**D5. How many objects are asked one inside another is bounded.**
One that answers with a new object each time has no end that identity could find. The bound itself
is in the router's code. The size and the nesting of plain lists and maps are not bounded, and
nothing guards against app code that never returns.

### Consequences

* Good, because an agent sees that a route has arguments, and of what type, whatever the app
  pushed.
* Bad, because the app's own conversion code runs more than once for each observation.
* Bad, because a type name says nothing about the value.

### Confirmation

Falsified if a route's argument leaves the router's fragment out or fails a navigation that
succeeded, or if the text form of an app's object reaches the fragment.
