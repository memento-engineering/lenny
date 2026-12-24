---
status: accepted
date: 2026-12-24
decision-makers:
  - 'Nico Spencer'
consulted: []
informed: []
register:
  spec: 1
  slug: core-screenshot-renders-the-views-composited-layers
  surfaces:
    - 'packages/leonard_flutter/lib/src/screenshot_extension.dart'
    - 'packages/leonard_flutter/lib/src/screenshot_config.dart'
  obsoletes: []
  updates:
    - a2-community-overlap-finding-adopt-dart-team-plumbing-keep-t
  obsoleted-by: null
  updated-by: []
  bead: lenny-8lgf5
  legacy-id: null
---

# core.screenshot renders the view's composited layers

## Context and Problem Statement

`lenny#a2-community-overlap-finding-adopt-dart-team-plumbing-keep-t` recommends taking
screenshots with Flutter's widget inspector and deleting lenny's own capture of the view's
layer. lenny did that. The inspector then failed on every app that starts with one page already
covered by another, on a Pixel 7a and on an iPad mini alike. A pull request (#227) went back to
the layer and was merged without being checked against that entry. On 2026-12-24 Nico Spencer
ruled that it stays.

## Decision Outcome

**D1. A screenshot renders the composited root layer of the view's render view, and the
inspector's screenshot is not used.** The inspector sizes its picture from the bounds of every
render object under the root. That includes a page an overlay keeps offstage and never laid out,
and reading the size of such a page fails a debug assertion. The layers hold only what was
painted, so a covered page cannot break them.

**D2. The lint suppression this needs is allowed in `captureRenderViewLayer` and nowhere else.**
Outside debug builds the root layer can be reached only through a protected member. One function
reads it, so one line carries the exception. This rules on reading the view's layer; it says
nothing about a suppression some other protected member needs.

**D3. Every other recommendation of the entry this one updates stands.** Only its advice to adopt
the inspector's screenshot and to delete the layer capture is replaced.

### Consequences

* Good, because an app can be captured whatever its page stack holds when it starts.
* Bad, because lenny again owns a capture path that leans on a protected member, which a Flutter
  release may change.

### Confirmation

Falsified if a screenshot is taken through the widget inspector, or if the view's layer is read
under a suppression outside `captureRenderViewLayer`. The question reopens when a Flutter ships
whose inspector captures a page stack that holds a page which was never laid out.
