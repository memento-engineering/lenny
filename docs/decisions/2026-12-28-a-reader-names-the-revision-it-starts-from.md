---
status: accepted
date: 2026-12-28
decision-makers:
  - "Nico Spencer"
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-reader-names-the-revision-it-starts-from"
  surfaces:
    - "packages/leonard_contract/lib/src/observation_tree.dart"
    - "packages/leonard_flutter/lib/src/binding/leonard_binding.dart"
    - "packages/leonard_flutter/lib/src/observation/observation_request.dart"
    - "packages/leonard_flutter/lib/src/observation/policy_loop.dart"
    - "packages/leonard_host/lib/src/exploration_host.dart"
  obsoletes: []
  updates:
    - "a-reply-files-every-fragment-under-its-namespace"
  obsoleted-by: null
  updated-by: []
  bead: "lenny-mexzy"
  legacy-id: null
---

# a reader names the revision it starts from

Without this entry: A later change would have the host remember its readers, answer an unknown revision with an error, or send changes that leave a reader with another document than the whole reply holds.

## Context and Problem Statement

A host sent the whole observation for every request, although little of a screen changes between
two turns of an agent. The host keeps one tree mounted, so it can say what changed. More than one
reader may ask, and a reply can be lost on its way. A panel that follows a running app also needs
an observation of an app that has not settled.

Nico Spencer approved the design this change belongs to on 2026-12-27 with “approved”. On its frame he ruled:
“genesis underwent a refactor to introduce a render tree. the leonard packages need to update to leverage this new tree. don't try to shoehorn anything... let's build leonard the right way and just announce breaking changes.”

## Decision Outcome

**D1. Every reply names its revision, and a reader may ask for what changed since one it holds.** The
reader says what it holds. A reader that names nothing gets the whole observation.

**D2. The host keeps eight revisions and no reader.** A list of readers would need a rule for those
that vanish, and it would be wrong after a lost reply. The revision that went unused for longest is
dropped first, so a reader that keeps asking keeps its place.

**D3. A revision the host does not hold is answered with the whole observation.** That is no error,
because the reader can go on from it. A host that restarted never takes an old revision for its own.

**D4. An observation in which nothing changed keeps its revision.** What the changes cannot carry, such
as the order of the members of a group, counts as no change.

**D5. A reader that applies changes and a reader that asks for the whole hold the same document.** So D1
of `lenny#the-app-sends-an-observation-whole-and-the-agent-cuts-it` stands: nothing is cut, and two
readers never disagree about what the document is.

**D6. A reader may ask for an observation that does not wait for the app to settle.** The reply says
whether the app was idle at that moment. It is one more policy beside those that wait, and those do
not change.

**D7. Two clauses give way in `lenny#a-reply-files-every-fragment-under-its-namespace`, for a reply to a
reader whose revision the host holds.**

* In its D1 it is
  “A host files everything it observed in one document, each fragment under the namespace that owns it.”
  Such a reply carries the changes in place of the document. Each change still says which namespace it
  is in, and what describes the reply still stands beside.
* In its Confirmation it is
  “if a fragment stands outside the document”.
  A change that brings a whole namespace carries its fragment, and this no longer falsifies that entry.

Both still hold for a whole reply. The rest of that entry stands, and the protocol version stays 3.

### Consequences

* Good, because a turn in which little changed costs little on the wire.
* Good, because a reader recovers from a lost reply by asking again from the revision it holds.
* Bad, because the host keeps up to eight observations in memory, less what they share.

### Confirmation

Falsified if changes applied to the document of the revision they start from give another document
than the whole reply of the same revision, or if the host keeps anything that names a reader.
