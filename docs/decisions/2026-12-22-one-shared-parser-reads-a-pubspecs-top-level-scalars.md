---
status: accepted
date: 2026-12-22
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "one-shared-parser-reads-a-pubspecs-top-level-scalars"
  surfaces:
    - "tool/pubspec_scalar.sh"
    - "tool/publish_guard.sh"
    - "tool/publish_scrub.sh"
    - "tool/publish_guard_test.sh"
  obsoletes: []
  updates:
    - "the-publish-workflow-guards-every-tag-before-it-publishes"
  obsoleted-by: null
  updated-by: []
  bead: "lenny-w1vgw"
  legacy-id: null
---

# One shared parser reads a pubspec's top-level scalars

## Context and Problem Statement

The publish guard and the scrub both need a pubspec's top-level values. The
guard parsed them, while the scrub matched the start of the line, so a package
whose value merely began like the opt-out was skipped unscanned. The entry this
one updates places the guard's parse rules in the guard's own script, where the
scrub cannot share them.

## Decision Outcome

The guard and the scrub read a pubspec's top-level scalars through one shared
parser. Neither keeps a copy of it, or a second rule of its own for such a
value.

The parser's rules live in `tool/pubspec_scalar.sh`.

This updates `lenny#the-publish-workflow-guards-every-tag-before-it-publishes`
on where those rules live, and on nothing else. The guard's check names, the
lines it prints and its other parse rules stay in `tool/publish_guard.sh`.

Why: `lenny#the-publish-guard-refuses-internal-references-in-package-text` has
every package scanned that does not opt out of publishing, and two parsers can
disagree about which those are. A copy could drift apart again.

This is falsified when the guard and the scrub read different values from the
same pubspec line.
