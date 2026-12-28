---
status: accepted
date: 2026-12-27
decision-makers:
  - 'Nico Spencer'
  - 'agent'
consulted: []
informed: []
register:
  spec: 1
  slug: the-router-reads-the-route-when-its-observers-report-a-change
  surfaces:
    - 'packages/leonard_router/lib/src/router_extension.dart'
    - 'packages/leonard_router/lib/src/router_perception.dart'
    - 'packages/leonard_router/lib/src/leonard_navigator_observer.dart'
  obsoletes: []
  updates:
    - an-extension-builds-its-perception-once
  obsoleted-by: null
  updated-by: []
  bead: lenny-d0aoe
  legacy-id: null
---

# the router reads the route when its observers report a change

Without this entry: A later change would read the route at every observation again, or take a route that is shown late for a defect.

## Context and Problem Statement

The router read the route at every observation, also when nothing had moved. An observer the app
installs hears of every push, pop, replacement and removal, so many apps need to be read only then.
Some of what the router shows can still change with no observer hearing of it.

Nico Spencer approved the design this change belongs to on 2026-12-27 with “approved”.

## Decision Outcome

**D1. The router reads the route when an observer reports a change, wherever the observers report
every change of what it shows.** Everywhere else it reads the route at each observation. Which cases
those are is in the router's code.

**D2. The router does not listen to a router delegate.** A delegate may change what it gives without
notice, so an app that has one is read at each observation.

**D3. Two things may be shown as they were at the last route change.** One is an arguments object the
app changes in place. The other is the last route of a navigator that left the screen, or lost its
observer, with no route change. Nothing reports either, and looking for them at each observation
would undo D1 for every app.

**D4. One rule gives way for the two things D3 names.** It is D2 of
`lenny#an-extension-builds-its-perception-once`:
“What the component reads is state a watcher keeps, or the observation clock.”
For everything else that rule stands.

### Consequences

* Good, because an observation before which nothing moved costs the router no work.
* Good, because the app's own conversion code runs less often.
* Bad, because an app that changes a route's arguments in place shows an agent old data until it
  navigates.

### Confirmation

Falsified if a change that an observer reported is missing from the next observation, or if an app
with a router delegate or with no observer is shown a route that is no longer current.
