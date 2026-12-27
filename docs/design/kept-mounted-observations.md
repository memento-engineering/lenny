# Observation trees stay mounted, and lenny sends what changed

Design for lenny-3hn26. **Draft, not approved.** Written on 2026-12-27.

Paths and lines are those of main at `c1593f2`. lenny-yoh91, which moves lenny to the data renderer
of `genesis_tree`, has not landed. Section 2 has to be read again on the code it leaves behind before
this document is final.

Ruled so far: the design covers the app and the wire. What the model reads is separate work
(Nico Spencer, 2026-12-27: "C"), and begins with lenny-dtg3v.

## 1. What it gives

- **An agent** gets the same observation as today. After the first, the app sends only what differs,
  and the agent puts the whole together. A lost reply costs one larger reply and no wrong state.
- **A person in DevTools** keeps the selection and the open branches when the panel reads again.
- **An extension author** writes `buildPerception()` as before. For a list whose items have an
  identity there is one component to use, `KeyedRecords`.
- **The app under test** does less work for each observation of a screen that changed little.

It does not lower the number of tokens the model reads.

## 2. The code today

- The core tree and each extension's tree are mounted, read and taken down one after the other, on
  one owner: `packages/leonard_flutter/lib/src/binding/leonard_binding.dart:666-744`. The pure-Dart
  host makes an owner for each extension:
  `packages/leonard_host/lib/src/exploration_host.dart:104-133`.
- For each extension the order is `prepareForObservation()`, `isPerceptionIdle()`,
  `buildPerception()`: `packages/leonard_contract/lib/src/perception_extension.dart:23-35`. An
  extension that throws is logged and left out of the reply.
- The agent works out the difference from two whole observations:
  `packages/leonard_agent/lib/src/observation/observation_differ.dart:19-24`. Its callers each keep
  the previous one: `packages/leonard_agent/lib/src/session.dart:212-223`,
  `packages/leonard_agent/lib/src/multi_host/multi_host_session.dart:257-265`,
  `packages/leonard_agent/lib/src/loop_driver/loop_driver.dart:269-274`.
- All typed reads go through one class, `ObservationPuller`:
  `packages/leonard_agent/lib/src/session/observation_puller.dart:50-90`.
- The Flutter host ignores a request field it does not know:
  `packages/leonard_flutter/lib/src/observation/observation_request.dart:172-196`. The pure-Dart host
  reads no parameters: `packages/leonard_host/lib/src/exploration_host.dart:62-66`.
- The agent disables an extension after three observations in a row whose fragment has an `error`
  member: `packages/leonard_agent/lib/src/loop_driver/loop_driver.dart:434-468`. Neither host sends
  that member today.
- A semantics node keeps its id between observations
  (`packages/leonard_flutter/lib/src/semantics/semantics_capture.dart:66-67`). A native element does
  not: its id is its position (`packages/leonard_native/lib/src/xcuitest_backend.dart:449`).

## 3. The design

### 3.1 In the app

**`KeptPerception`** (new, in `leonard_contract`) holds one tree: a `TreeBinding`, a `Document` and a
`ChangePainter`. A host has one for the core and one for each extension. It mounts at the first read.
Each read marks the root, pumps, and returns the painter's `current`. It replaces the
`PerceptionReader` of lenny-yoh91 in both hosts.

**`KeyedRecords(name, records, keyOf:)`** (new, in `leonard_contract`) shows a list of maps or
scalars as a `Sequence`, with one `JsonData` for each item, keyed by `keyOf(item)`. It keeps the
component it made for each key and passes the same one again when the item is deep-equal, so genesis
skips that subtree. A key that occurs twice gets its occurrence number added.

**`ObservationHistory`** (new, in `leonard_contract`) holds the last eight replies as snapshots, each
under a revision. Snapshots share what did not change.

After its last `await`, a host reads the trees, makes the snapshot and takes the revision without
giving up its turn. Two requests that overlap cannot mix.

### 3.2 On the wire

A request may carry `since`:

| `since` | Reply |
|---|---|
| absent | what is sent today, with no new member |
| `none` | the whole observation, with `revision` |
| a revision the app holds | `revision`, `base`, `changes` and `stability` |
| any other value | the whole observation, with `revision` |

- `changes` is a JSON Patch (RFC 6902). It applies to the value of the reply named by `base`, without
  its `revision` and `stability`.
- `stability` and `screenshot_png_b64` describe one reply and not the app's state. They are sent
  whole, are not in a tree, and are never in `changes`.
- When nothing changed, `changes` is empty and `revision` equals `base`.
- When the changes would be longer than the whole, the whole is sent.
- A revision is a random word made when the host starts, and a counter. A restarted app therefore
  never takes an old revision for its own.
- A request that has `errorCursor` as well as `since` gets the whole and no `revision`, because its
  list of errors is filtered.

### 3.3 In the agent

`ObservationPuller` keeps the last whole value and its revision, applies `changes` to a copy, and
returns the same typed `Observation` as today. It moves on only after the patch applied. If `base` is
not what it asked from, or the patch does not apply, it drops what it holds and asks once more with
`since=none`. Everything above it stays as it is.

The rebuilt value is deep-equal to the whole one. The order of members in an object may differ,
because a JSON Patch does not carry it.

## 4. The questions

### The wire between app and agent

**Does a reply carry the whole, the changes, or both?** One of the two, as the table says. Both would
save nothing. Changes alone would leave a new reader with nothing to start from.

**In what form?** JSON Patch, from `JsonPatchFormatter`. Turned down: a form of lenny's own, with node
ids in place of positions. It is easier to read in a log, but would need a writer, a reader and tests
that genesis already has for JSON Patch.

**Old agent and new app?** It sends no `since` and gets today's reply. **New agent and old app?** The
app ignores `since` and sends no `revision`, so the agent treats the reply as whole. Turned down: a
version in the handshake, which would be a second statement of what the reply already shows.

### The differ on the agent's side

**What happens to `ObservationDiffer`, its types, the prompts and the trajectories?** They stay. The
differ compares two whole observations that the puller rebuilt. Turned down: making `ObservationDiff`
from the patch. It would need a second path for old apps, and a patch has no old values, which
`NodeChange` needs. The plain comparison takes 0.1 ms for 300 records.

**Which side works out the difference when hosts are merged?** Each app does so for its own reply.
There is one puller for each host, so each has its own revision, and the merge gets whole
observations as today.

### Several readers, and a reply that does not arrive whole

**How does the app know what each reader saw last?** The reader says so, in `since`. Turned down: a
reader id with state kept in the app, which would need a rule for readers that vanish, and would be
wrong after a lost reply.

**After a lost reply?** The reader asks again with the revision it still has. It gets the changes from
there, or the whole when the app no longer has it.

**What counts as seen when a reply was cut?** What was sent. The core list is cut to the budget
*before* it is mounted, so the snapshot is the cut one, and a record that fits later arrives as an
`add`. Two readers with different budgets are both served correctly, but records near the cut are
mounted again when they alternate. An extension over its budget is held in the snapshot as its marker,
and is replaced whole when the marker comes or goes. Turned down: giving a cut reply no revision,
because large screens would then never get changes.

**When does the app forget a reader?** It knows none. It drops the revision that was unused for
longest when there are more than eight, and all of them when it stops. Eight lets a few readers each
lose a few replies. A reader that is dropped gets one whole reply.

### The idle gate

**What happens to the tree of an idle extension?** It stays mounted and is not read, and
`buildPerception()` is not called. The namespace leaves the reply as a `remove` and returns as an
`add`. An extension that was never active has no tree. Turned down: unmounting, which would lose the
ids DevTools uses.

**Does the order hold with several readers?** Yes. `prepareForObservation()` moves pending changes
into a list that every reader reads; it does not hand them to one reader. For riverpod:
`packages/leonard_riverpod/lib/src/internals.dart:63-68`. The doc comment of the hook will say so.

### One extension that fails

**How is it kept from the others?** By a binding of its own. genesis on main now also holds a failed
build at its own place in the tree. Separate bindings stay, because extensions are idle and are
disposed at different times.

**What does a reader see?**

- A part inside an extension fails: the rest of the fragment is sent, and the part is a node named
  `error-<n>` with `message` and `context`, as genesis gives it.
- The whole extension fails (its hooks, `buildPerception()`, its top component, or the paint): the
  fragment is `{"error": {"message": …, "context": …}}`. To a request without `since` it is left out,
  as today.

The second form switches on a rule the agent has had all along: three in a row disable the extension
for the rest of the run. See section 9.

**When it recovers?** Every read rebuilds the root, so the failed part is tried again by itself. The
error is replaced by the data.

**What does genesis-h23 change?** The above assumes it. It is on genesis main and not on pub.dev, so
the build waits for its release, genesis-b61. lenny must override `BuildOwner.reportError`, because
the default hands the error to the zone as uncaught, and that is the zone of the app under test.

### Rebuilding

**What makes a tree build again?** The read. `KeptPerception` marks its root each time, and nothing
else has to. Turned down: extensions that announce changes. Every author would have to get that
right, and a missed one would send old data without a sign. `KeyedRecords` makes an unneeded rebuild
cheap.

**A value that differs in every build, such as `elapsed_ms`?** It is sent. Each request in flight
costs two short `replace` operations, and only while it is in flight. Turned down: sending the start
time, because the model does not know the time now.

### Which values stay `JsonData`

| Fragment | Value | Shown as | Key |
|---|---|---|---|
| core | `semantics` | `KeyedRecords` | `id` |
| core | `errors` | `KeyedRecords` | `seq` |
| core | `routes`, `route_layers` | `JsonData` | – |
| dio | `in_flight`, `recent_completed` | `KeyedRecords` | `id` |
| riverpod | `invalidatable_providers` | `KeyedRecords` | the provider id |
| riverpod | `recent_state_changes` | `KeyedRecords` | the `StateChange` object |
| router | `stack`, `arguments`, `navigators` | `JsonData` | – |
| native | `elements` | `JsonData` | – |
| tmux | sessions, panes | `Node`, as today | the tmux id |

The rule: a key where items have an identity that outlives one read and the list can shift. The route
lists hold a few items and have no such identity. A native element's id is its position, so a key
would match what the position matches already.

**Route arguments that are not data?** The router turns them into data first. Null, booleans, finite
numbers, strings, lists and maps stay. An object whose `toJson()` works becomes its result. Anything
else, and a value that contains itself, becomes its type name in angle brackets, such as
`"<DateTime>"`. Turned down: `toString()`, which can be long and is the app's own code.

**What does an outside author have to do?** Nothing, beyond the move that lenny-yoh91 asks for. Using
`KeyedRecords` is worth it for a list that shifts.

### DevTools

**What does the panel read?** `get_diagnostics_tree`, in contract version 1, now from the mounted
trees. A `KeyedRecords` is projected as one property, as the plain list is today, so
`packages/leonard_devtools/lib` does not change. Turned down: having the panel read the document's
JSON, as the genesis sketch says, because it would lose types and ids and need a second contract.

**Do ids stay the same?** Yes, while the tree is mounted. After a failure and in a restarted app they
are new, and the panel falls back to the root
(`packages/leonard_devtools/lib/src/diagnostics/tree_snapshot_view.dart:21-23`).

## 5. The wire, in full

First observation. Request: `{"policy": "action-relative", "since": "none"}`

```json
{"type": "Observation", "value": {
  "revision": "k3f9-1",
  "semantics": [
    {"id": 1, "role": "button", "label": "Add", "actions": ["tap"], "rect": [0, 0, 80, 48]},
    {"id": 2, "role": "text", "label": "0 items", "rect": [0, 48, 80, 72]}
  ],
  "routes": ["/"], "route_layers": [], "errors": [],
  "stability": {"policy": "action-relative", "terminated_by": "idle", "duration_ms": 34, "framework_busy": {}, "extensions_busy": [], "settled": true},
  "extensions": {"router": {"current_route_name": "/", "arguments": null}}
}}
```

A later one. A label changed, a node joined and dio became active. Request:
`{"policy": "action-relative", "since": "k3f9-1"}`

```json
{"type": "Observation", "value": {
  "revision": "k3f9-2", "base": "k3f9-1",
  "changes": [
    {"op": "add", "path": "/semantics/2", "value": {"id": 3, "role": "text", "label": "Milk", "rect": [0, 72, 80, 96]}},
    {"op": "replace", "path": "/semantics/1/label", "value": "1 item"},
    {"op": "add", "path": "/extensions/dio", "value": {"in_flight": [], "recent_completed": [{"id": "r1", "method": "POST", "host": "api.example.com", "path": "/items", "status": 201, "duration_ms": 82}]}}
  ],
  "stability": {"policy": "action-relative", "terminated_by": "idle", "duration_ms": 120, "framework_busy": {}, "extensions_busy": [], "settled": true}
}}
```

One that was cut. The node with id 3 did not fit, and `k3f9-3` says so. Request:
`{"policy": "action-relative", "since": "none", "coreBudgetBytes": "560"}`

```json
{"type": "Observation", "value": {
  "revision": "k3f9-3",
  "semantics": [
    {"id": 1, "role": "button", "label": "Add", "actions": ["tap"], "rect": [0, 0, 80, 48]},
    {"id": 2, "role": "text", "label": "1 item", "rect": [0, 48, 80, 72]}
  ],
  "routes": ["/"], "route_layers": [], "errors": [],
  "stability": {"policy": "action-relative", "terminated_by": "idle", "duration_ms": 20, "framework_busy": {}, "extensions_busy": [], "settled": true},
  "_truncated": true, "originalBytes": 588, "budgetBytes": 560, "droppedNodes": 1,
  "extensions": {"router": {"current_route_name": "/", "arguments": null},
    "dio": {"in_flight": [], "recent_completed": [{"id": "r1", "method": "POST", "host": "api.example.com", "path": "/items", "status": 201, "duration_ms": 82}]}}
}}
```

After a lost reply. The reader never got `k3f9-2` and asks from `k3f9-1` again. A second item has
joined since. Request: `{"policy": "action-relative", "since": "k3f9-1"}`

```json
{"type": "Observation", "value": {
  "revision": "k3f9-4", "base": "k3f9-1",
  "changes": [
    {"op": "add", "path": "/semantics/2", "value": {"id": 3, "role": "text", "label": "Milk", "rect": [0, 72, 80, 96]}},
    {"op": "add", "path": "/semantics/3", "value": {"id": 4, "role": "text", "label": "Eggs", "rect": [0, 96, 80, 120]}},
    {"op": "replace", "path": "/semantics/1/label", "value": "2 items"},
    {"op": "add", "path": "/extensions/dio", "value": {"in_flight": [], "recent_completed": [{"id": "r1", "method": "POST", "host": "api.example.com", "path": "/items", "status": 201, "duration_ms": 82}]}}
  ],
  "stability": {"policy": "action-relative", "terminated_by": "idle", "duration_ms": 41, "framework_busy": {}, "extensions_busy": [], "settled": true}
}}
```

The byte counts in the cut example are made up. The rest follows sections 3 and 4.

## 6. Numbers

Time for one observation's tree work, median, on a desktop Mac:

| Records | What changed | Mounted anew | Kept, positional | Kept, keyed | Bytes: whole / keyed changes |
|---|---|---|---|---|---|
| 30 | one label | 0.24 ms | 0.14 ms | 0.07 ms | 4,726 / 159 |
| 300 | nothing | 2.5 ms | 1.2 ms | 0.4 ms | 48,147 / 0 |
| 300 | one label | 2.6 ms | 1.3 ms | 0.5 ms | 48,147 / 163 |
| 300 | one item at the front | 2.6 ms | 4.2 ms | 0.5 ms | 48,147 / 44 |
| 2,000 | nothing | 30 ms | 11 ms | 2.2 ms | 325,547 / 0 |
| 2,000 | one label | 31 ms | 12 ms | 2.9 ms | 325,547 / 159 |

- **How.** A program outside the repository ran genesis main at `7898c87`, compiled ahead of time with
  Dart 3.14.3, on made-up records of about 160 bytes. "Mounted anew" is what lenny-yoh91 will do.
  "Kept" includes the comparison and the patch. The item at the front joined and left in turn, and
  the 44 bytes are for the leaving.
- **Not in it.** The code that ships today, which uses `genesis_perception`; the settle wait; a phone.
  The tree would in practice hold at most the records that fit the budget: 339 in the case below.
- **Beside it.** In a widget test, JIT, reading the semantics tree took 0.8 ms for 304 records and
  1.7 ms for 2,004. Cutting those 2,004 to the default budget took **1,976 ms**, because
  `packages/leonard_flutter/lib/src/observation/budgeted_json.dart:96-105` encodes the whole reply
  again for each dropped record. That is a bug of today with a bead of its own.
- **A plain comparison** of the two lists by id, with no tree, took 0.1 ms for 300 records and 0.7 ms
  for 2,000. See section 9.

The numbers are taken again on the code of lenny-yoh91, and in a running app, before this is final.

## 7. Decision entries

One new entry, filed with the build: an observation tree stays mounted, a reader names the revision it
starts from, and the reply holds what was sent and not what was cut. It updates
`lenny#adr-0002-perception-migration`, whose zone 1 leaves the puller and the wire as they are; both
change here, and only by addition. `lenny#adr-0001-declarative-perception-framework` and
`lenny#core-reports-route-layers-from-semantics` hold unchanged. The entry that lenny-yoh91 files about
`PerceptionReader` is updated too.

## 8. Build beads, in order

1. **leonard packages take the genesis release that holds a failed build in place.** Waits for
   genesis-b61 and lenny-yoh91. Test: an extension that throws leaves the others in the reply, and
   nothing reaches the app's zone.
2. **An observation tree stays mounted between reads, and a reply is unchanged.** `KeptPerception` in
   both hosts and in the diagnostics tree. Tests: the golden files hold; a `State` in a tree is not
   disposed between reads; the diagnostics ids are the same in two reads; the idle gate.
3. **A list whose items have an identity is keyed by it.** `KeyedRecords`, and the table in section 4.
   Tests: an item put at the front gives one change; the golden files hold; the projection is
   unchanged.
4. **The router shows any route argument as data.** Tests: a `DateTime`, a cycle, a throwing
   `toJson()`, NaN.
5. **A host answers a request that names a revision with the changes since then.** Both hosts. Tests:
   the four examples of section 5; two readers in turn; a ninth revision; a restarted host; for random
   sequences of states and budgets, the patch applied to the base equals the whole.
6. **The agent asks for changes and rebuilds the whole observation.** Tests: old app; lost reply; a
   patch that does not apply; two hosts; the prompt and the trajectory are the same as with whole
   replies.
7. **An extension that fails as a whole says so in its fragment.** Tests: the `error` member; recovery;
   three in a row disable it; a request without `since` is as today.

Beads 1 to 4 change nothing an agent sees, except the route arguments of 4.

## 9. Open for the owner

1. **Is the tree worth it for the core alone?** For the semantics list a plain comparison by id is
   about five times faster than the keyed tree, and would need no genesis release. The tree is chosen
   because one mechanism then serves the core and every extension, nested parts included, and gives
   DevTools lasting ids. Both cost well under a frame at the sizes that fit the budget.
2. **May a failing extension be disabled?** Bead 7 makes the agent's rule of three real for the first
   time. The other choice is to send the error under another name and never disable.
