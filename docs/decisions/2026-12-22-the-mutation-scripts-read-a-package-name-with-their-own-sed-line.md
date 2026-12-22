---
status: accepted
date: 2026-12-22
decision-makers:
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "the-mutation-scripts-read-a-package-name-with-their-own-sed-line"
  surfaces:
    - "tool/run_mutation_flutter.sh"
    - "packages/leonard_cli/lib/assets/tools/leonard/run_mutation.sh"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: "lenny-g3a8p"
  legacy-id: null
---

# The mutation scripts read a package name with their own sed line

## Context and Problem Statement

`lenny#one-shared-parser-reads-a-pubspecs-top-level-scalars` has a title that
reads as repository-wide, while its ruling names only the publish guard and the
scrub. The two mutation scripts, `tool/run_mutation_flutter.sh` and
`packages/leonard_cli/lib/assets/tools/leonard/run_mutation.sh`, read a
package's name from its pubspec themselves, each with its own sed line. No
entry says whether they should move to the shared parser.

## Decision Outcome

Both mutation scripts keep their own sed read of the package name.

The shared-parser ruling binds only the publish guard and the scrub, and does
not reach the mutation scripts. That ruling,
`lenny#one-shared-parser-reads-a-pubspecs-top-level-scalars`, is unchanged.

Why: the vended runner is installed into consumer repositories without
`tool/pubspec_scalar.sh` beside it, under
`lenny#a3-mutation-strategy-vends-through-leonard-assets`, so it cannot source
the shared parser there. Neither script's read decides what is published or
scanned, so the reason for one shared parser does not apply to them.

This is falsified when either script's reading of the name decides whether a
package is published or scanned.
