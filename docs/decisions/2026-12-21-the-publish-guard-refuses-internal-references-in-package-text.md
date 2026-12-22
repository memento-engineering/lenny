---
status: accepted
date: 2026-12-21
decision-makers: ["agent"]
consulted: []
informed: []
register:
  spec: 1
  slug: the-publish-guard-refuses-internal-references-in-package-text
  surfaces:
    - "tool/publish_scrub.sh"
    - "tool/publish_scrub.txt"
    - "tool/publish_guard.sh"
    - "tool/publish_guard_test.sh"
    - ".github/workflows/ci.yaml"
    - ".github/workflows/publish.yml"
  obsoletes: []
  updates: [the-publish-workflow-guards-every-tag-before-it-publishes]
  obsoleted-by: null
  updated-by: []
  bead: lenny-65wrb
  legacy-id: null
---

# The publish guard refuses internal references in package text

## Context and Problem Statement

A package's README, changelog, library and example ship to pub.dev as they
stand at the tagged commit. A decision number, a mention of this register or a
spike's name means nothing to a reader there, and nothing in this repository
stopped one from shipping. A published version cannot be withdrawn, and a line
in an old changelog section ships again with every later version.

`lenny#the-publish-workflow-guards-every-tag-before-it-publishes` has the
publish guard refuse a tag on three grounds, none of which reads the package's
text.

## Decision Outcome

The publish guard refuses a tag whose package text carries an internal
reference. Package text is the README, the changelog, the library and the
example. This is a fourth refusal beside the three of the entry this one
updates, and those three stand unchanged.

The same scrub runs on every pull request, over every package whose pubspec
does not opt out of publishing. A hit is caught where it is written, before a
tag exists to refuse.

A hit is rewritten, never baselined. A shipped line cannot be withdrawn, and a
baseline would hide it from every later tag.

The scrub judges what files say, not what they are called.

The scrub fails closed. Text it cannot read, patterns it cannot load, or a
scrub the guard cannot find refuses the tag.

The patterns live in `tool/publish_scrub.txt`, and the lines the scrub prints
live in `tool/publish_scrub.sh`.

Why: a package's text reaches readers who cannot follow an internal reference,
and the guard is the last point before it ships.

This is falsified when a published version's README, changelog, library or
example matches one of the patterns at its tagged commit.

### Consequences

* Good, because an internal reference fails the pull request that adds it,
  while the line is still cheap to change.
* Good, because a tag pushed by any route is held to the same check.
* Bad, because a package that uses one of these words in its ordinary sense
  must be reworded, or the patterns narrowed, before it can publish.
