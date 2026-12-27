# lenny on the genesis render tree: one mounted tree, and replies that carry what changed

Design for lenny-3hn26. **Approved** by Nico Spencer on 2026-12-27: "approved". It replaces a first
draft, which kept every old agent and old reply working.

Paths and lines are those of lenny main at `c1593f2`, and of genesis main at `7898c87`. lenny-yoh91,
which moves lenny off `genesis_perception`, is built and not merged. Each build bead reads the code
it changes again, on the main that lenny-yoh91 leaves.

## 0. What the owner ruled

All by Nico Spencer on 2026-12-27, in his words.

| On | Ruling |
|---|---|
| The frame of the design | "genesis underwent a refactor to introduce a render tree. the leonard packages need to update to leverage this new tree. don't try to shoehorn anything... let's build leonard the right way and just announce breaking changes." |
| What the model reads | "C": the app and the wire are this design, and the prompt is separate work that begins with lenny-dtg3v. |
| The shape in section 3, and where genesis's three gaps go | "yes, and all three go into genesis" |
| The byte budget | "Do we need cutting if we're going to be properly maintaining the tree and getting changes painted from it?" Then, told that only the prompt still needs a limit: "Agent keeps the cut for now" |
| The DevTools panel | "Read the observation" |
| An extension that keeps failing | "Show it, never disable" |
| lenny-yoh91 | "Let it land, release nothing" |
| This document | "approved" |

## 1. What it gives

- **An agent** asks for an observation and names the last one it has. It gets what differs. A lost
  reply costs one larger reply and no wrong state.
- **A person in DevTools** sees the same observation the agent sees, and keeps the selection and the
  open branches while it changes.
- **An extension author** keeps the extension's state in a `StateNotifier` and writes one component
  that watches it. The component is mounted once. There is no hook to call before a read and no
  idle flag.
- **The app under test** builds only the parts of the tree whose state changed.

It breaks every earlier agent, host and extension. The protocol version goes from 2 to 3, and nothing
of version 2 is kept.

It does not lower the number of tokens the model reads. That is the prompt work.

## 2. The code today

- **Every observation mounts, reads and takes down every tree.** The core and each extension in turn,
  on one owner: `packages/leonard_flutter/lib/src/binding/leonard_binding.dart:666-744`. The
  pure-Dart host makes an owner for each extension:
  `packages/leonard_host/lib/src/exploration_host.dart:111-133`. lenny-yoh91 keeps this, in a class
  named `PerceptionReader`.
- **A read drives three hooks in order:** `prepareForObservation()`, `isPerceptionIdle()`,
  `buildPerception()`: `packages/leonard_contract/lib/src/perception_extension.dart:23-35`. An
  extension that throws is logged and left out, which reads the same as an idle one.
- **A list is one opaque field.** The core holds `semantics`, `routes`, `route_layers` and `errors`
  each as one `Field`: `packages/leonard_flutter/lib/src/observation/core_perception.dart:57-60`. No item
  has an element or a key.
- **The app cuts each reply to a byte budget:** 32,768 bytes for the core and 1,024 for an extension,
  2,048 for all of them (`packages/leonard_flutter/lib/src/observation/budgeted_json.dart:54,114,117`).
- **The agent works out the difference** from two whole observations
  (`packages/leonard_agent/lib/src/observation/observation_differ.dart:19-24`), at three places:
  `packages/leonard_agent/lib/src/session.dart:220`,
  `packages/leonard_agent/lib/src/multi_host/multi_host_session.dart:262`,
  `packages/leonard_agent/lib/src/loop_driver/loop_driver.dart:274`.
- **The agent writes the whole observation into every prompt:**
  `packages/leonard_agent/lib/src/prompt/observation_renderer.dart:25-39`.
- **The agent disables an extension** after three observations in a row whose fragment has an `error`
  member: `packages/leonard_agent/lib/src/loop_driver/loop_driver.dart:434-468`. No host sends that
  member.
- **The agent reads the protocol version and compares it with nothing:**
  `packages/leonard_agent/lib/src/vm_service_client.dart:117-125`. The version is `'2'`:
  `packages/leonard_contract/lib/src/protocol.dart:5`.
- **DevTools reads a second tree,** `get_diagnostics_tree`, built by the same mount and take-down
  (`packages/leonard_flutter/lib/src/binding/leonard_binding.dart:758-829`) and selected by element
  id (`packages/leonard_devtools/lib/src/diagnostics/tree_snapshot_view.dart:15-23`).
- **A semantics node keeps its id** between observations
  (`packages/leonard_flutter/lib/src/semantics/semantics_capture.dart:66-67`). A native element's id
  is its position (`packages/leonard_native/lib/src/xcuitest_backend.dart:449`).

## 3. The design

### 3.1 The tree

A host has one `TreeBinding` and one element tree, mounted when the host starts and taken down when
it stops.

```
TreeBinding(owner: LeonardBuildOwner)
└─ StateNotifierProvider<ObservationClock, ObservationTime>.value
   └─ ObservationRoot                      a Fragment
      ├─ Document(painter: <core>,   child: core.buildPerception())
      ├─ Document(painter: <router>, child: router.buildPerception())
      └─ Document(painter: <dio>,    child: dio.buildPerception())
```

- **One binding, one frame, one set of providers.** genesis holds a failed build at its element, so
  one extension that throws no longer costs the others their frame.
- **One `Document` and one `ChangePainter` for each namespace.** A paint that is refused, as for two
  children of one name, then stops only that namespace. The namespace is the name of the fragment,
  and the name of the datum at the top of a document is not sent.
- **`LeonardBuildOwner`** overrides `reportError`. The default hands an error to the current zone,
  which is the zone of the app under test. lenny writes each report to the log with
  `developer.log`, under the name `leonard`.
- **`ObservationTree`** (new, in `leonard_contract`) is the class that holds all of this. Both hosts
  use it. It replaces the `PerceptionReader` of lenny-yoh91.

### 3.2 The contract

```dart
mixin PerceptionExtension on LeonardExtension {
  /// The component that shows this extension's data. The host calls this
  /// once, when it mounts its tree, and keeps the result mounted.
  Component buildPerception();
}
```

`prepareForObservation()` and `isPerceptionIdle()` are removed. Three rules take their place:

1. **State lives in a notifier.** The watcher an extension already has (an interceptor, a provider
   observer, a poll loop) writes a `StateNotifier`. The component reads it with `context.watch` or
   `context.select`. Nothing else has to say that something changed.
2. **An idle extension shows nothing.** Its component builds `const Fragment()`, the document shows
   no datum, and the namespace is absent from the observation.
3. **A value that depends on the moment of the read watches the clock.** The host provides
   `ObservationTime` and ticks it once for each observation. A component that watches it builds for
   each observation, and no other does. This is for a value such as `elapsed_ms`, and for state that
   can only be read and never watched, such as a `Navigator` with no observer installed.

```dart
final class DioTracker extends StateNotifier<DioState> { /* the interceptor sets state */ }

@override
Component buildPerception() => StateNotifierProvider<DioTracker, DioState>.value(
  value: _tracker,
  child: const DioView(),
);

final class DioView extends StatelessComponent {
  const DioView();

  @override
  Component build(BuildContext context) {
    final dio = context.watch<DioState>();
    if (dio.isEmpty) return const Fragment();
    return Node('dio', children: [
      Sequence('in_flight', children: [
        Each(dio.inFlight, keyOf: (r) => r.id, builder: (r, key) => InFlightView(r, key: key)),
      ]),
      Sequence('recent_completed', children: [
        Each(dio.recent, keyOf: (r) => r.id, builder: (r, key) => CompletedView(r, key: key)),
      ]),
    ]);
  }
}
```

`Fragment` and `Each` are what genesis gains: section 3.7.

### 3.3 The core is an extension

The core fragment is the perception of the core extension, under the namespace `core`. It holds
`semantics`, `route_layers` and `errors`. The deprecated `routes` list is removed. The pure-Dart host
has no core, as today.

Flutter's semantics tree has to be read, and the read is asynchronous. So the Flutter host reads it
after the settle and sets the notifier. That is the one pull in the design.

### 3.4 One observation

```dart
await settle(request);                 // the policy loop, unchanged
semantics.state = await capture();     // Flutter host only
clock.tick();
binding.pump();                        // builds what those two made dirty, and what was waiting
final revision = history.record(painters);
return history.has(request.since)
    ? changesFrom(request.since, revision)
    : whole(revision);
```

Nothing is awaited between `capture()` and the reply, so two requests that overlap cannot mix.
`pump()` takes a notifier's change that is still waiting; the measuring program of section 6 relies
on that.

`history` keeps the last eight revisions. An entry holds, for each namespace, the `DataSnapshot` of
its painter, or nothing, or the error that was sent for it. Snapshots share what did not change, so
eight cost little more than one.

### 3.5 The wire, protocol version 3

`ext.leonard.core.get_stable_observation` takes:

| Parameter | Meaning |
|---|---|
| `policy` | `action-relative`, `quiet-frame`, `bounded-stability` as today, and the new `none`: no wait |
| `since` | the revision the reader holds, or absent |
| `includeScreenshot`, and the policy's times | as today |

`coreBudgetBytes`, `extensionBudgets` and `errorCursor` are removed.

A reply is one of two forms:

```
{"revision": R, "document": {<namespace>: <fragment>, …}, "stability": {…}}
{"revision": R, "base": B, "changes": [<JSON Patch>], "stability": {…}}
```

- The second form is sent when `since` names a revision the host holds. Otherwise the first.
- `changes` is a JSON Patch (RFC 6902) that turns the document of `base` into the document of
  `revision`. `JsonPatchFormatter` writes it for each namespace, and the host puts the namespace in
  place of the first part of each path.
- When nothing changed, `changes` is empty and `revision` equals `base`.
- A revision is a random word made when the host starts, and a counter. A restarted host never takes
  an old revision for its own.
- `stability` and `screenshot_png_b64` describe one reply. They are in no tree and never in
  `changes`.
- The handshake says `"protocolVersion": "3"`. An agent that finds another version stops, with an
  error that names both.

### 3.6 The agent, and DevTools

- **`ObservationPuller`** keeps the document and its revision, for each host. It applies `changes`
  to a copy and moves on only when the patch applied. If `base` is not what it asked from, or the
  patch does not apply, it drops what it holds and asks again with no `since`.
- **The cut moves here.** The puller cuts the observation it rebuilt, with the code and the defaults
  the app has today, before anything above it sees the result. So the differ, the prompt and the
  trajectory get what they get today. The cut leaves when the prompt work no longer needs it.
- **`ObservationDiffer` stays.** It compares two rebuilt observations. Ruling C keeps the prompt out
  of this design.
- **`ExtensionFailureTracker` and the `extension_disabled` event are removed.**
- **The DevTools panel** asks with `policy: none` and `since`, applies `changes`, and shows groups,
  lists and scalars as a tree. Selection and open branches are kept by path.
  `get_diagnostics_tree`, contract version 1 and the projection are removed.
- **`ext.leonard.core.dump_tree`** (new) returns `toStringDeep()` of the root element as text, for an
  extension author who wants element ids, component types and keys.

### 3.7 What genesis gains

Three additions, ruled into genesis. Each is a draft bead in genesis's store and is designed there:
genesis-ggr, genesis-c70 and genesis-4fg.
What lenny needs of each:

**`Fragment`**: a component that shows what its children show and nothing itself.

```dart
final class Fragment extends MultiChildComponent {
  const Fragment({super.children, super.key});
}
```

`const Fragment()` shows nothing. Today the only way to show no datum, or several from one build, is
a subclass of `MultiChildComponent` that each consumer writes.

**`Each<T>`**: one child for each item of a list, and the same component again for an item that is
equal.

```dart
final class Each<T extends Object> extends StatefulComponent {
  const Each(this.items, {required this.keyOf, required this.builder, super.key});

  final List<T> items;
  final Object Function(T item) keyOf;
  final Component Function(T item, Key key) builder;
}
```

- It builds a `Fragment`, so it stands under a `Sequence`, a `Node` or any other parent.
- It keeps, for each key, the last item and the component built for it. An item that is `==` to the
  last one gets that component, and the tree skips its subtree because the component is identical.
  The fast path of genesis#a18-port-the-identical-config-fast-path-into-branch-reconcil does not
  change.
- `builder` must depend on the item alone. A component it builds reads anything else from the
  context.
- Two items with one key throw `ArgumentError`.

Without it a new list of 2,000 equal items runs 2,000 updates: section 6.

**`TreeBinding.framesEnabled`**: when false, a mark schedules no frame, and `pump()` still runs one.
Flutter's `SchedulerBinding.framesEnabled` does the same while an app is paused. lenny sets it false
and pumps for each observation, so the tree does no work between reads. Until genesis has it, lenny
runs with frames on and is correct: a frame for a small change elsewhere took 2 µs, and a paint costs
as much as the list it touches is long.

**A finding, not ruled.** A paint that throws is reported with the words "running the paint step of
DocumentOwner" and no element (`packages/tree/lib/src/binding.dart:490-498,575-583` in genesis). With several documents under one binding, lenny cannot tell which namespace it was. That
namespace keeps the fragment it last painted, and the report is in the log. The draft genesis-c1x
asks for the report to name its document.

## 4. The questions

### The wire between app and agent

**Does a reply carry the whole, the changes, or both?** One of the two: section 3.5. Both would save
nothing, and changes alone leave a new reader with nothing to start from.

**In what form?** JSON Patch, from `JsonPatchFormatter`. Turned down: a form of lenny's own, with
node ids in place of positions. genesis has the writer and a replay proof for JSON Patch already.

**Old agent and new app, new agent and old app?** Neither works. The handshake names version 3 and
the other side stops with an error that names both versions. Turned down: an absent `since` that
gets today's reply, which was the first draft.

### The differ on the agent's side

**What happens to `ObservationDiffer`, its types, the prompts and the trajectories?** They stay, and
get the same input as today: section 3.6. Turned down: making `ObservationDiff` from the patch, and
writing the patch into the prompt. Both change what the model reads, which ruling C keeps out.

**Which side works out the difference when hosts are merged?** Each app, for its own reply. There is
one puller for each host, each with its own revision, and the merge gets whole observations.

### Several readers, and a reply that does not arrive whole

**How does the app know what each reader saw last?** The reader says so, in `since`. Turned down: a
reader id with state kept in the app, which needs a rule for readers that vanish and is wrong after
a lost reply.

**After a lost reply?** The reader asks again with the revision it still has, and gets the changes
from there, or the whole when the host no longer holds it.

**What counts as seen when a reply was cut?** No reply is cut. The app sends the whole document or
the whole of what changed. Turned down: a cut before the tree is built, which makes the tree hold a
cut list and makes two readers with two budgets disagree about what the document is.

**When does the app forget a reader?** It knows none. It drops the revision that was unused for
longest when it holds more than eight, and all of them when it stops.

### The idle gate

**What happens to the tree of an idle extension?** It stays mounted and shows nothing: rule 2 of
section 3.2. The namespace leaves the reply as a `remove` and returns as an `add`. Turned down:
unmounting, which would drop the extension's providers and state.

**Does the order of `prepareForObservation()` and `isPerceptionIdle()` hold with several readers?**
Both are removed. riverpod's hook moved pending changes into a list with a turn number that was
always 0 (`packages/leonard_riverpod/lib/src/internals.dart:63-68`); the observer now writes the
notifier directly.

### One extension that fails

**How is it kept from the others?** genesis holds a failed build at its element. A document of its
own keeps a refused paint to its namespace.

**What does a reader see?**

- A part inside an extension fails: the rest of the fragment is sent, and the part is a member named
  `error-<n>` with `message` and `context`, as genesis gives it.
- The top of an extension fails, or `buildPerception()` throws, or its value cannot be written as
  JSON: the fragment is `{"error": {"message": …, "context": …}}`.

**When it recovers?** genesis builds a failed element again only for an ordinary reason. For an
extension that is the next change of its notifier, or the next tick for a part that watches the
clock. The error is then replaced by the data. Turned down: marking failed parts for each
observation, which would build a part that fails every time, every time.

**What does genesis-h23 change?** The design stands on it. It is on genesis main and not on pub.dev;
genesis-b61 releases it.

**May the agent disable it?** No. The error is in the observation, and the rule of three is removed.

### Rebuilding

**What makes a mounted tree build again?** A notifier that changed, and the clock for a component
that watches it. Turned down: marking each root for each read, which is the first draft and builds
everything every time.

**A value that differs in every build, such as `elapsed_ms`?** `InFlightView` watches
`ObservationTime` and works it out from there. Each request in flight costs two short `replace`
operations for each observation, and only while it is in flight.

### Which values are components

| Fragment | Value | Shown as | Key |
|---|---|---|---|
| core | `semantics` | `Each` of node components | node id |
| core | a node's `actions`, `state`, `rect`, `scroll` | `JsonData` | – |
| core | `errors` | `Each` | `seq` |
| core | `route_layers` | `JsonData` | – |
| dio | `in_flight`, `recent_completed` | `Each` | request id |
| riverpod | `invalidatable_providers` | `Each` | provider id |
| riverpod | `recent_state_changes` | `Each` | a number the tracker gives each change |
| router | `stack`, `navigators` | `JsonData` | – |
| router | `arguments` | `JsonData`, after the conversion below | – |
| native | `elements` | `Each` | element id, which is its position |
| tmux | sessions, panes | `Node` for each, inside `Each` | the tmux id |

The rule: `Each` where a list can be long or its items can shift, and `JsonData` for a short value
that is read as one thing. A native element's id is its position, so its key matches what position
would; `Each` is used for the skip of an equal item.

**Route arguments that are not data?** The router turns them into data first. Null, booleans, finite
numbers, strings, lists and maps with string keys stay. An object whose `toJson()` works becomes its
result. Anything else, and a value that contains itself, becomes its type name in angle brackets,
such as `"<DateTime>"`. Turned down: `toString()`, which can be long and is the app's own code.

**What does an extension author outside this repository have to do?** Move the extension's state
into a `StateNotifier`, return a component from `buildPerception()` that watches it, and delete the
two hooks. An extension that reads plain state it cannot watch has its component watch
`ObservationTime` and read in `build`.

### DevTools

**What does the panel read, and does contract version 1 stay?** The observation, as one more reader.
Contract version 1 is removed with `get_diagnostics_tree`. Turned down: keeping lenny's own copy of
the projection that genesis retired.

**Do the ids it uses for selection stay the same?** Selection is by path. A path in a group holds for
as long as the member does. A path in a list is a position, so the selection moves to the next item
when the selected one leaves.

## 5. The wire, in full

First observation. Request: `{"policy": "action-relative"}`

```json
{"type": "Observation", "value": {
  "revision": "k3f9-1",
  "document": {
    "core": {
      "semantics": [
        {"id": 1, "role": "button", "label": "Add", "actions": ["tap"], "rect": [0, 0, 80, 48]},
        {"id": 2, "role": "text", "label": "0 items", "actions": [], "rect": [0, 48, 80, 72]}
      ],
      "route_layers": [{"node": 1, "name": "/"}],
      "errors": []
    },
    "router": {"current_route_name": "/", "arguments": null}
  },
  "stability": {"policy": "action-relative", "terminated_by": "idle", "duration_ms": 34, "framework_busy": {}, "extensions_busy": [], "settled": true}
}}
```

A later one. A node joined, a label changed and dio became active. Request:
`{"policy": "action-relative", "since": "k3f9-1"}`

```json
{"type": "Observation", "value": {
  "revision": "k3f9-2", "base": "k3f9-1",
  "changes": [
    {"op": "add", "path": "/core/semantics/2", "value": {"id": 3, "role": "text", "label": "Milk", "actions": [], "rect": [0, 72, 80, 96]}},
    {"op": "replace", "path": "/core/semantics/1/label", "value": "1 item"},
    {"op": "add", "path": "/dio", "value": {"in_flight": [], "recent_completed": [{"id": "r1", "method": "POST", "host": "api.example.com", "path": "/items", "status": 201, "duration_ms": 82}]}}
  ],
  "stability": {"policy": "action-relative", "terminated_by": "idle", "duration_ms": 120, "framework_busy": {}, "extensions_busy": [], "settled": true}
}}
```

One in which an extension failed. The bead asked for a reply that was cut; no reply is cut, so this
takes its place. The router's component threw. Request:
`{"policy": "action-relative", "since": "k3f9-2"}`

```json
{"type": "Observation", "value": {
  "revision": "k3f9-3", "base": "k3f9-2",
  "changes": [
    {"op": "remove", "path": "/router"},
    {"op": "add", "path": "/router", "value": {"error": {"message": "Bad state: no navigator", "context": "building RouterView"}}}
  ],
  "stability": {"policy": "action-relative", "terminated_by": "idle", "duration_ms": 18, "framework_busy": {}, "extensions_busy": [], "settled": true}
}}
```

After a lost reply. The reader never got `k3f9-2` and asks from `k3f9-1` again. A second item has
joined since, and the router failed. Request: `{"policy": "action-relative", "since": "k3f9-1"}`

```json
{"type": "Observation", "value": {
  "revision": "k3f9-4", "base": "k3f9-1",
  "changes": [
    {"op": "add", "path": "/core/semantics/2", "value": {"id": 3, "role": "text", "label": "Milk", "actions": [], "rect": [0, 72, 80, 96]}},
    {"op": "add", "path": "/core/semantics/3", "value": {"id": 4, "role": "text", "label": "Eggs", "actions": [], "rect": [0, 96, 80, 120]}},
    {"op": "replace", "path": "/core/semantics/1/label", "value": "2 items"},
    {"op": "remove", "path": "/router"},
    {"op": "add", "path": "/router", "value": {"error": {"message": "Bad state: no navigator", "context": "building RouterView"}}},
    {"op": "add", "path": "/dio", "value": {"in_flight": [], "recent_completed": [{"id": "r1", "method": "POST", "host": "api.example.com", "path": "/items", "status": 201, "duration_ms": 82}]}}
  ],
  "stability": {"policy": "action-relative", "terminated_by": "idle", "duration_ms": 41, "framework_busy": {}, "extensions_busy": [], "settled": true}
}}
```

## 6. Numbers

Tree work in the app for one observation, median of 50, and the bytes of the reply's document or
changes:

| Nodes | What changed | Mounted anew | Kept, with `Each` | Kept, without | Bytes: whole / changes |
|---|---|---|---|---|---|
| 30 | nothing | 0.24 ms | 0.03 ms | 0.09 ms | 3,513 / 2 |
| 30 | one label | 0.24 ms | 0.05 ms | 0.11 ms | 3,513 / 73 |
| 300 | nothing | 2.5 ms | 0.31 ms | 1.1 ms | 36,092 / 2 |
| 300 | one label | 2.5 ms | 0.44 ms | 1.3 ms | 36,092 / 74 |
| 300 | one item at the front | 2.5 ms | 0.41 ms | 1.1 ms | 36,092 / 137 |
| 2,000 | nothing | 27 ms | 2.1 ms | 8.9 ms | 246,343 / 2 |
| 2,000 | one label | 27 ms | 3.2 ms | 10 ms | 246,343 / 74 |
| 2,000 | one item at the front | 27 ms | 3.0 ms | 9.3 ms | 246,343 / 137 |

- **How.** A program outside the repository ran genesis main at `7898c87`, compiled ahead of time
  with Dart 3.12.2 on an Apple silicon Mac, on made-up nodes of about 120 bytes with five members
  each.
- **Mounted anew** is what lenny-yoh91 does: attach a `Document` over one `JsonData`, read, encode,
  detach.
- **Kept** is this design: set the notifier, `pump()`, compare with the last snapshot, write the
  patch, encode. "With `Each`" stands in for the genesis component with a few lines that keep the
  component of an equal item.
- **Today's code** uses `genesis_perception`, where a list is one field, so its tree does almost no
  work: encoding alone took 0.27 ms for 300 nodes and 1.7 ms for 2,000. It sends the whole each
  time, cut to 32,768 bytes.
- **Not in it.** Reading Flutter's semantics tree, the settle wait, a phone, and the time the agent
  takes to apply a patch.
- **A frame for a change elsewhere,** with 2,000 nodes mounted and unchanged, took 0.002 ms.

Build bead 8 takes the numbers again in a running app.

## 7. Decision entries

Filed with the build beads that carry them, with the decisions tool:

1. **A host keeps one observation tree mounted, with a document for each namespace.** It updates
   `lenny#adr-0002-perception-migration`, whose strategy leaves the harness and the wire as they
   are, and the entry lenny-yoh91 files about `PerceptionReader`.
2. **An extension keeps its state in a notifier and builds its perception once.** It updates
   `lenny#adr-0001-declarative-perception-framework`: a build is still synchronous and only reads,
   and what it reads is now a notifier or the clock.
3. **A reader names the revision it starts from, and protocol version 3 keeps nothing of version 2.**
4. **The app never cuts an observation; the agent cuts what it hands on.**
5. **The DevTools panel reads the observation, and there is no diagnostics contract.**
6. **A failed extension is shown in place and never disabled.**

`lenny#core-reports-route-layers-from-semantics` and
`lenny#the-router-stack-is-kept-by-an-installed-navigator-observer` hold unchanged.

## 8. Build beads, in order

In genesis, drafts now, opened when this design is approved:

- **G1. A `Fragment` shows what its children show.**
- **G2. `Each` builds one child for each item and keeps the component of an equal item.** After G1.
- **G3. A binding with frames disabled schedules none and still pumps.**
- **G4. The report of a paint that threw names its document.** A finding; the owner has not ruled on
  it.

In lenny, each after lenny-yoh91 and after the genesis release that carries the held failures, G1 and
G2:

1. **The agent cuts the observation it rebuilt, and the app sends it whole.** The budget parameters
   and the app's cut are removed. Tests: the prompt and the trajectory for a screen over the budget
   are the same as before; a reply over 32,768 bytes arrives whole.
2. **A host keeps one tree mounted, and each extension builds its perception once.**
   `ObservationTree`, `ObservationTime`, the new mixin, both hosts, the core as an extension, the
   reply `{revision, document, stability}`, protocol version 3 and its check. Each extension's
   component watches the clock and reads the state it reads today. `PerceptionReader` is removed.
   Tests: a `State` in the tree is not disposed between reads; an extension that throws leaves the
   others in the reply and nothing reaches the app's zone; an idle extension is absent; an agent of
   another version stops with both versions named.
3. **The core shows each semantics node and each error as a keyed component.** Tests: one changed
   label builds one node's subtree; a node at the front gives one change.
4. **dio keeps its state in a notifier.** Tests: no observation, no build; `elapsed_ms` moves with
   the clock; idle.
5. **riverpod keeps its state in a notifier.**
6. **The router keeps its state in a notifier and shows any route argument as data.** Tests: a
   `DateTime`, a cycle, a throwing `toJson()`, NaN; no observer installed.
7. **native and tmux keep their state in a notifier.**
8. **A host answers a request that names a revision with the changes since then.** Tests: the four
   replies of section 5; two readers in turn; a ninth revision; a restarted host; for random
   histories, the patch applied to the base equals the whole.
9. **The agent asks for changes and rebuilds the whole observation.** Tests: a lost reply; a patch
   that does not apply; two hosts; the prompt and the trajectory are the same as with whole replies.
10. **A failed extension is shown in place, and the agent never disables one.** Tests: the `error`
    member; recovery at the next change; `ExtensionFailureTracker` is gone.
11. **The DevTools panel reads the observation.** `get_diagnostics_tree` and its contract are
    removed, and `dump_tree` is added. Tests: selection holds across a change; an `error` member is
    shown as one.
12. **lenny disables frames and pumps for each observation.** After G3.

Beads 4 to 7 are independent of each other. No prerelease is published before bead 9.

## 9. Left open at approval

1. **G4.** Whether the report of a failed paint names its document is genesis's call. Without it, an
   extension with two members of one name keeps its last fragment and says so only in the log.
2. **The names `Each` and `Fragment`.** They are proposals. genesis designs them.
3. **`policy: none`.** The DevTools panel needs an observation with no wait. The other choice is a
   second method with no policy.
