---
status: accepted
date: 2026-12-28
decision-makers:
  - 'Nico Spencer'
  - 'agent'
consulted: []
informed: []
register:
  spec: 1
  slug: 'the-agent-holds-each-hosts-last-document-whole'
  surfaces:
    - 'packages/leonard_agent/lib/src/session/observation_puller.dart'
    - 'packages/leonard_agent/lib/src/observation/json_patch.dart'
  obsoletes: []
  updates:
    - 'the-app-sends-an-observation-whole-and-the-agent-cuts-it'
  obsoleted-by: null
  updated-by: []
  bead: 'lenny-9e99t'
  legacy-id: null
---

# the agent holds each host's last document whole

Without this entry: A later change would cut the document the agent holds, keep asking a host whose replies cannot be used, or add a second reader of changes beside the agent's.

## Context and Problem Statement

A host answers a reader that names a revision with what changed since then. The agent named none, so
it got the whole observation every turn. To use changes it has to keep the document they start from.
`lenny#the-app-sends-an-observation-whole-and-the-agent-cuts-it` left open what becomes of the cut then.

Nico Spencer approved the design this change belongs to on 2026-12-27 with “approved”. On its frame he ruled:
“genesis underwent a refactor to introduce a render tree. the leonard packages need to update to leverage this new tree. don't try to shoehorn anything... let's build leonard the right way and just announce breaking changes.”

## Decision Outcome

**D1. The agent holds the last document of each host as the host sent it.** It is never cut, because the
next changes may name a part that a cut would have dropped. The cut is made anew from it for each
observation that is handed on. A raw probe neither uses what is held nor replaces it.

**D2. Only a reply the agent could use replaces what it holds.** After a lost reply it asks again from
the same revision.

**D3. After changes it cannot use, the agent asks once for the whole observation, and then gives up.** A
host that sends two such replies in a row is broken. More tries would hide that.

**D4. Nothing above the pull can tell how an observation came.** The diff is still made from two typed
observations, and no prompt and no trajectory holds the changes as they were sent.

**D5. The agent's own code applies the changes, and it is public so that the DevTools panel uses the
same.** A package for four operations would be a dependency that saves about a hundred lines.

**D6. One clause gives way in D2 of `lenny#the-app-sends-an-observation-whole-and-the-agent-cuts-it`:**
“before anything but a raw probe reads the reply”.
The agent now reads the changes into the document it holds before it cuts. The rest of that entry stands,
and its open question, “The question reopens when the agent is sent changes in place of whole observations.”,
is answered: the cut stays, and it stays with the agent.

### Consequences

* Good, because a turn in which little changed costs little on the wire, and the model reads the same.
* Good, because a lost reply costs one more request and never a wrong document.
* Bad, because the agent keeps one whole document in memory for each host and copies it every turn.
* Bad, because members inside an extension's fragment can come in another order than in a whole reply.

### Confirmation

Falsified if a held document has a mark of a cut in it, if changes give another observation than the
whole reply of the same revision, or if one pull makes more than two requests.
