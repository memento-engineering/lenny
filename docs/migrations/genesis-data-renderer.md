# Genesis data renderer migration

`genesis_perception` is retired. Its vocabulary now lives in `genesis_tree`,
next to a renderer that turns a tree into data, so an extension depends on
`genesis_tree` instead:

```yaml
dependencies:
  genesis_tree: ^0.7.0-dev.3
```

Use the hosted constraint; do not commit an exact pin or a path override.

Extension namespaces and observation shapes do not change, and
`buildPerception()` stays synchronous. An override that still
returns `Seed` keeps working.

## Names

| Before, in `genesis_perception` | Now |
| --- | --- |
| `StatelessPerception` | `StatelessComponent`, in `package:genesis_tree/genesis_tree.dart` |
| `PerceptionContext` | `BuildContext`, in `package:genesis_tree/genesis_tree.dart` |
| `Node`, `Field` | the same names, in `package:genesis_tree/data.dart` |
| a `Field` that holds a list or a map | `JsonData(name, value)`, in `package:genesis_tree/data.dart` |
| `PerceptionOwner` with `serializePerceptionFragment` | `ObservationTree.read`, in `package:leonard_contract/leonard_contract.dart` |
| `projectPerceptionTree` | nothing: read the observation, or dump the tree with `ObservationTree.dumpTree`, in `package:leonard_contract/leonard_contract.dart` |

`package:leonard_flutter/contract.dart` exports `ObservationTree` too.

A host now builds an extension's component once and keeps it mounted. What that
asks of an extension is in
[`kept-mounted-observations.md`](kept-mounted-observations.md).

```dart
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';

class QueuePerception extends StatelessComponent {
  const QueuePerception(this.paused, this.jobs);

  final bool paused;
  final List<Map<String, Object?>> jobs;

  @override
  Component build(BuildContext context) => Node(
    'queue',
    children: <Component>[
      Field('paused', paused),
      JsonData('jobs', jobs),
    ],
  );
}
```

## Values

- `Field` takes null, a string, a number, a bool or an enum, which is sent by
  its name. It throws `ArgumentError` for anything else, a list or a map
  included.
- `JsonData` takes a list or a map as well. It throws `ArgumentError` for a
  value JSON cannot hold, such as a `DateTime`, a `Set` or a map with a key
  that is not a string. Convert such a value first, for example with
  `toIso8601String()`.
- Two fields of one name in a `Node` throw `StateError`, where the last one
  used to win.

A host shows the failure of an extension that throws in its place and sends the
others.

## Reading a fragment in a test

`ObservationTree` mounts the component and reads it as often as you ask:

```dart
final tree = ObservationTree(
  sources: {'queue': extension.buildPerception},
  log: printOnFailure,
);
addTearDown(tree.dispose);

expect(tree.read()['queue'], <String, Object?>{
  'paused': false,
  'jobs': <Object?>[],
});
```

## Files that also import Flutter

Flutter has its own `Element` and `BuildContext`. Import both Genesis libraries
under the prefix `genesis`:

```dart
import 'package:flutter/widgets.dart';
import 'package:genesis_tree/data.dart' as genesis;
import 'package:genesis_tree/genesis_tree.dart' as genesis;
```
