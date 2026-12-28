# Leonard extension authoring guide

Leonard extensions contribute tools, busy-state signals, and optionally one
structured observation fragment. The same `leonard_contract` API runs in the
pure-Dart `ExplorationHost` and Flutter's `LeonardBinding`.

## The extension contract

Every extension implements `LeonardExtension`. An observing extension also
mixes in `PerceptionExtension`:

```dart
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:leonard_contract/leonard_contract.dart';

class CounterExtension extends LeonardExtension with PerceptionExtension {
  int count = 0;

  @override
  String get namespace => 'counter';

  @override
  List<LeonardTool> get tools => const <LeonardTool>[];

  @override
  Future<void> initialize(ExtensionContext context) async {}

  @override
  Component buildPerception() => CounterPerception(this);

  @override
  Future<BusyState> busyState() async => BusyState.idle;

  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}

  @override
  Future<void> dispose() async {}
}

class CounterPerception extends StatelessComponent {
  const CounterPerception(this.extension, {super.key});

  final CounterExtension extension;

  @override
  Component build(BuildContext context) {
    context.watch<ObservationTime>();
    return Node(
      'counter',
      children: <Component>[Field('count', extension.count)],
    );
  }
}
```

`PerceptionExtension` has one member, `buildPerception()`, and it is synchronous
by contract. The host calls it once, after `initialize()`, and keeps the
returned `Component` mounted. At each observation it sends what the component's
root `Node` holds beneath `document.<namespace>`. Three rules follow:

1. The component is built once and stays mounted. Read state in the component's
   `build`, not in `buildPerception()`, and hand the component the object that
   holds the state, not a value taken from it. A `State` in the component lasts
   from one observation to the next.
2. An extension with nothing to show builds `const Fragment()`. The host then
   leaves its namespace out, and the namespace is back as soon as the component
   builds a `Node` again.
3. A value that depends on the moment of the read comes from
   `context.watch<ObservationTime>()`, which gives the `number` and the `moment`
   of the observation. A component that watches it is built once for each
   observation. So a component that reads a plain field, which tells nobody when
   it changes, watches it too, as the one above does. A component that watches a
   notifier of its own needs no clock and is built only when that changes.

A `Field` holds one scalar: null, a string, a number, a bool or an enum. A list
or a map goes in a `JsonData(name, value)`. Convert a value JSON cannot hold,
such as a `DateTime`, before you put it in either. A `JsonData` that is given one
is shown as an error in its own place, and a `Field` that is given one fails the
component above it.

To read a fragment yourself, in a test for example, mount the extension in an
`ObservationTree`, which is what both hosts use:

```dart
final tree = ObservationTree(
  sources: {'counter': extension.buildPerception},
  log: print,
);
print(tree.read()['counter']); // {count: 0}
extension.count = 1;
print(tree.read()['counter']); // {count: 1}
tree.dispose();
```

The Observation tab of the DevTools panel shows a person the same observation,
of the app that DevTools is connected to.

## Dump the tree

An observation holds data, and not where it came from. When you need to know
which component is mounted, under which key and with which element id, dump the
tree. In a test that is `tree.dumpTree()`. On a running host, call
`ext.leonard.core.dump_tree` over the VM service. The reply is a map whose one
member, `tree`, is the text. The document of the extension above reads so in it:

```text
_DocumentElement
  componentType: Document (info)
  key: [ValueKey<(String, int)> <(counter, 1)>] (info)
  mounted: true (info)
  dirty: false (info)
  elementId: 5 (info)
  StatelessElement
    componentType: _Perception (info)
    mounted: true (info)
    dirty: false (info)
    elementId: 6 (info)
    StatelessElement
      componentType: CounterPerception (info)
      mounted: true (info)
      dirty: false (info)
      elementId: 7 (info)
      _DataListElement
        componentType: Node (info)
        name: counter (info)
        mounted: true (info)
        dirty: false (info)
        elementId: 8 (info)
        _DataLeafElement
          componentType: Field (info)
          name: count (info)
          value: 1 (info)
          mounted: true (info)
          dirty: false (info)
          elementId: 9 (info)
```

The key of a `Document` holds the namespace and how often it was mounted.

A dump shows the tree as the last observation left it and builds nothing, so
make an observation first. An element that says `dirty: true` has a change that
waits for the next one. An extension whose `buildPerception()` threw has mounted
nothing, and is not in the text.

The text is for a person. Do not parse it: its form can change with
`genesis_tree`.

## Pull-free perception

Build is a pure read. It must not write state, perform I/O, execute effects, or
start asynchronous work. Track asynchronous sources out of band and cache their
latest snapshot:

```dart
class ProcessExtension extends LeonardExtension with PerceptionExtension {
  StreamSubscription<ProcessSnapshot>? _subscription;
  ProcessSnapshot? _latest;

  @override
  Future<void> initialize(ExtensionContext context) async {
    _subscription = snapshots.listen((snapshot) => _latest = snapshot);
  }

  @override
  Component buildPerception() => ProcessPerception(() => _latest);

  @override
  Future<void> dispose() async => _subscription?.cancel();

  // namespace, tools, busyState, and onActionExecuted omitted.
}

class ProcessPerception extends StatelessComponent {
  const ProcessPerception(this.latest, {super.key});

  final ProcessSnapshot? Function() latest;

  @override
  Component build(BuildContext context) {
    context.watch<ObservationTime>();
    final snapshot = latest();
    if (snapshot == null) return const Fragment();
    return Node(
      'process',
      children: <Component>[Field('pid', snapshot.pid)],
    );
  }
}
```

Each part has one job:

- `initialize()` starts watchers, subscriptions, and polling loops.
- The watcher records a change when it happens. Nothing is left over for the
  moment of an observation, because no hook runs before one.
- `buildPerception()` hands over the component, once.
- The component's `build` synchronously reads the current in-memory snapshot, or
  builds `const Fragment()` when there is none.

The Riverpod extension's observer records a provider change when the container
reports it. The tmux and native extensions update their cached snapshots from
watchers started by `initialize()`. None of them gathers during build.

## Tools and busy state

A tool name is a bare token. The host prefixes it with the extension namespace:

```dart
class RefreshTool extends LeonardTool {
  const RefreshTool(this.refresh);

  final Future<void> Function() refresh;

  @override
  String get name => 'refresh';

  @override
  String get description => 'Refresh the cached external state.';

  @override
  JsonSchema get inputSchema => const JsonSchema(<String, Object?>{
    'type': 'object',
    'additionalProperties': false,
  });

  @override
  Future<ToolResult> call(Map<String, Object?> args) async {
    try {
      await refresh();
      return const ToolResult(ok: true);
    } on Object catch (error) {
      return ToolResult(ok: false, error: '$error');
    }
  }
}
```

Return `BusyState(isBusy: true, ...)` only for extension-owned asynchronous work
the host cannot see. Flutter frames, layout, animations, and scheduler work are
already tracked by the host.

If a tool accepts an extension-owned identifier, include that identifier in the
perception fragment so the agent can discover it. Keep fragments bounded: the
Flutter host sends a fragment whole, and
the agent applies the byte budgets to the reply before the model sees it.

## Flutter imports

Flutter and Genesis both define `Element` and `BuildContext`. Prefix Genesis in
mixed files so framework types remain unambiguous:

```dart
import 'package:flutter/widgets.dart';
import 'package:genesis_tree/data.dart' as genesis;
import 'package:genesis_tree/genesis_tree.dart' as genesis;

class FlutterAwarePerception extends genesis.StatelessComponent {
  const FlutterAwarePerception(this.flutterElement);

  final Element flutterElement;

  @override
  genesis.Component build(genesis.BuildContext context) => genesis.Node(
    'flutter_aware',
    children: <genesis.Component>[
      genesis.Field('widget', flutterElement.widget.runtimeType.toString()),
    ],
  );
}
```

Do not hide a collision by accidentally retargeting to Flutter's tree classes.
Genesis `Element` is a mounted component; Flutter `Element` is a mounted widget.

## Host registration

Pure Dart:

```dart
final host = ExplorationHost(extensions: <LeonardExtension>[
  CounterExtension(),
]);
await host.install();
```

Flutter:

```dart
void main() {
  LeonardBinding.ensureInitialized(
    extensions: <LeonardExtension>[CounterExtension()],
  );
  runApp(const App());
}
```

A Flutter host then answers with one document that holds the core's fragment and
the extension's, each under its namespace:

```json
{
  "revision": "k3f9-1",
  "document": {
    "core": {
      "semantics": [
        {"id": 1, "role": "button", "rect": [0, 0, 120, 48], "label": "Add"}
      ],
      "route_layers": [],
      "errors": []
    },
    "counter": {"count": 0}
  },
  "stability": {
    "policy": "action-relative",
    "terminated_by": "idle",
    "duration_ms": 48,
    "settled": true,
    "framework_busy": {
      "transient_callbacks": 0,
      "persistent_callbacks": 1,
      "microtasks": 0,
      "last_frame_commit_us": 1203000,
      "recent_skipped_frames": 0
    },
    "extensions_busy": []
  }
}
```

A reader sends in `since` the revision it holds and gets the changes from there.
These are the parameters of such a request:

```json
{"since": "k3f9-1"}
```

When the count went from 0 to 1 since then, the reply is this, with `stability`
beside it as above:

```json
{
  "revision": "k3f9-2",
  "base": "k3f9-1",
  "changes": [
    {"op": "replace", "path": "/counter/count", "value": 1}
  ]
}
```

`changes` is a JSON Patch (RFC 6902) from the document of `base` to that of
`revision`. A host that does not hold the revision answers with the whole
document.

Give the items of a list, and the members that come and go, a key. An item that
joins at the front of a list is then one `add`. Without keys the items are
matched by position, and it is a change of every item after it. The items of a
list in a `JsonData` have no keys, so write a `Sequence` of components with keys
where items join, leave or move. The order of the members of a `Node` is no
change.

A pure-Dart host sends `revision` and `document`, or `revision`, `base` and
`changes`, and no `stability`. Its document has no `core` in it.

Runnable examples exercise both hosts:

- [`packages/leonard_host/example/canonical_perception_extension.dart`](../packages/leonard_host/example/canonical_perception_extension.dart)
- [`packages/leonard_flutter/example/diagnostic_fixture/lib/main.dart`](../packages/leonard_flutter/example/diagnostic_fixture/lib/main.dart)

## Compatibility

Genesis keeps deprecated identity-preserving aliases for the retired tree
vocabulary. An existing extension whose override still returns `Seed` remains
compatible with `PerceptionExtension.buildPerception() -> Component`. New code
should use `Component`, `Element`, `BuildContext`, and `BuildOwner`; alias
removal will be a separate migration after consumers have moved.

Three migration pages cover older extensions:

- [`migrations/kept-mounted-observations.md`](migrations/kept-mounted-observations.md)
  moves an extension to the component that is built once and stays mounted.
- [`migrations/genesis-data-renderer.md`](migrations/genesis-data-renderer.md)
  moves an extension to `genesis_tree` and its data renderer.
- [`migrations/genesis-component-api.md`](migrations/genesis-component-api.md)
  is the earlier move from `Seed` and `Branch` to `Component` and `Element`.

## Authoring conventions

Choose a short package-aligned namespace matching `^[a-z][a-z0-9_]*$`. The
registry rejects duplicates. The same token scopes tools
(`<namespace>.<tool>`), VM-service extensions
(`ext.leonard.<namespace>.<suffix>`), and the observation fragment.

The host treats `JsonSchema.raw` as an opaque JSON Schema document. Validate
arguments inside `LeonardTool.call`, return structured errors for expected bad
input, and keep tool names free of dots because the registry adds the namespace.

The agent applies a byte budget to each extension's fragment from a Flutter
host: 1,024 bytes, with 2,048 for all of that host's extensions together, so
shares shrink as extensions are added. A fragment over its share is replaced by
a mark that holds only its size. Aggregate large state, omit irrelevant
payloads, and expose tools for detail instead of returning an unbounded tree.
Build `const Fragment()` when the namespace has nothing useful to contribute.

`onActionExecuted()` receives the fully qualified tool name after any tool
runs. Use it to invalidate caches or stage watcher work, not to perform hidden
work during the next build.

## Reference extensions

The repository's extensions are worked examples of the contract:

- `leonard_router` projects a synchronous route snapshot and contributes the
  `router.navigate` tool.
- `leonard_riverpod` observes provider changes out of band and records each one
  when it happens.
- `leonard_dio` tracks requests through an interceptor and reports busy while
  requests are in flight.
- `leonard_tmux` and `leonard_native` watch external processes and cache their
  latest snapshots before build.

Each of them builds `const Fragment()` while it has nothing to show.
`leonard_dio` keeps its requests in a notifier that its component watches, and
only a request in flight watches `ObservationTime`. The elapsed time it shows is
worked out from the clock that stamped the start of the request.
`leonard_riverpod` watches the notifier its observer writes, and the others watch
`ObservationTime` for state that nothing announces. `leonard_router` watches it only
while its observers do not cover what it shows.

## Anti-patterns

Do not subclass or replace `LeonardBinding` from an extension. The binding owns
Flutter's binding slot and composes extensions through registration.

Do not read state in `buildPerception()`. It is called once, so a value read
there is read once: `CounterPerception(count)` shows the first count at every
observation. Read the value in the component's `build`.

Do not perform file, network, process, platform, or widget-tree traversal from
`build()` or `buildPerception()`. Move it to a watcher, listener, frame hook, or
tool action and publish an immutable snapshot for build to read.

Do not swallow unexpected observation or busy-state failures. Hosts isolate a
failing extension and log the failure. Silently converting every exception to
an empty fragment hides broken state and makes the extension disappear without
evidence.

Do not return full response bodies, provider graphs, accessibility documents,
or element trees by default. Prefer stable identifiers and compact summaries.

## Packaged extension metadata

An extension package may ship `extension/exploration/config.yaml` so future
hosts can discover its constructor without package-specific code:

```yaml
namespace: counter
class: CounterExtension
library: package:counter_leonard/counter_leonard.dart
constructor:
  positional: []
  named: {}
```

The version-1 host does not read this file yet. It is a packaging convention,
not a second registration API.

## Versioning posture

Adding a tool or an observation field is non-breaking because clients discover
tools through the handshake and treat unknown fragment fields opaquely.
Refining busy-state heuristics is also non-breaking while the `BusyState` shape
is stable. Changing a tool schema, removing a field, or changing a persisted or
wire key requires an explicit compatibility decision.

## Custom-widget extensions

Apps with sparse Flutter semantics can add a design-system-specific extension.
Observe bespoke Flutter widgets from an out-of-band tree watcher or frame hook,
cache compact `{type, key, label}` records, and expose those cached records from
a synchronous Genesis component. If a tool accepts a key minted by the
extension, surface that key in the fragment so the agent can discover it.

Keep Flutter's `Element` for the widget-tree walk and Genesis's
`genesis.Element` for the mounted perception tree. The build method reads only
the cached records; it does not traverse `WidgetsBinding.instance.rootElement`.

## Failure behavior

Hosts isolate observation failures per extension, and every failure is logged
with its stack trace. An extension that fails stays in the observation, where the
agent reads what went wrong. It keeps its tools, and it is never disabled. The
other extensions are sent as usual.

When one part of an extension failed, that part is a member `error-<n>` of the
fragment, with a `message` and a `context`, beside the other members:

```json
{"count": 3, "error-1": {"message": "Bad state: no items", "context": "building Items#12"}}
```

The rest stays mounted and keeps its `State`. The part is built again when the
state it watches changes, or at the next observation when it watches
`ObservationTime`, and its data then takes the error's place.

A part that may fail belongs in a component of its own.
Give each part of a list that changes a key that names it, such as a `ValueKey`
of its id. A part with no key is known by its position only, so when the parts
before it change while it fails, its error can stay after the cause is over.

When the whole extension failed, its fragment is
`{"error": {"message": …, "context": …}}`. An earlier fragment is never sent in
its place. The component is mounted fresh at the next observation, so its `State`
starts over. That happens for:

- an error above the top `Node`;
- an error of a `Field` directly beneath the top `Node`, or of an `initState`
  there;
- an error of a hook such as `didChangeDependencies` that throws when a value it
  watches changes;
- two members of one name in a `Node`.

Two whole failures differ. A fragment that holds a NaN or an infinity is shown as
the same `error`, but its component stays mounted and keeps its `State`. An
extension whose `buildPerception()` itself throws shows that error in every
observation, because the method is not called again.

Tool calls should catch expected operational errors and return
`ToolResult(ok: false, error: ...)`.
Always release subscriptions, clients, and other lifecycle-owned resources from
`dispose()`.
