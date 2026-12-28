# Kept-mounted observations migration

A host used to call an extension's `buildPerception()` at every observation,
mount what it returned, read it and take it down again. Now it calls
`buildPerception()` once, after `initialize()`, and keeps the component mounted.
An observation reads the mounted component.

Your extension needs changes if it mixes in `PerceptionExtension`. Its namespace,
its tools and the shape of its fragment stay as they are.

| Before | Now |
| --- | --- |
| `buildPerception()` is called at each observation | it is called once, and its component stays mounted |
| `isPerceptionIdle()` returns `true` | the component builds `const Fragment()` |
| `prepareForObservation()` publishes buffered changes | the watcher records a change when it happens |
| a clock read in `buildPerception()` | `context.watch<ObservationTime>()` in `build` |
| `PerceptionReader` in a test | `ObservationTree` |

`Fragment` needs `genesis_tree` 0.7.0-dev.3 or newer:

```yaml
dependencies:
  genesis_tree: ^0.7.0-dev.3
```

## Before

```dart
class QueueExtension extends LeonardExtension with PerceptionExtension {
  final List<Job> _arrived = <Job>[];
  final List<Job> _jobs = <Job>[];

  @override
  Future<void> initialize(ExtensionContext context) async {
    queue.listen(_arrived.add);
  }

  @override
  void prepareForObservation() {
    _jobs.addAll(_arrived);
    _arrived.clear();
  }

  @override
  bool isPerceptionIdle() => _jobs.isEmpty;

  @override
  Component buildPerception() => QueuePerception(_jobs.length, DateTime.now());

  // The other members omitted.
}

class QueuePerception extends StatelessComponent {
  const QueuePerception(this.waiting, this.now);

  final int waiting;
  final DateTime now;

  @override
  Component build(BuildContext context) => Node(
    'queue',
    children: <Component>[
      Field('waiting', waiting),
      Field('read_at', now.toIso8601String()),
    ],
  );
}
```

## After

```dart
class QueueExtension extends LeonardExtension with PerceptionExtension {
  final List<Job> _jobs = <Job>[];

  @override
  Future<void> initialize(ExtensionContext context) async {
    queue.listen(_jobs.add);
  }

  @override
  Component buildPerception() => QueuePerception(_jobs);

  // The other members omitted.
}

class QueuePerception extends StatelessComponent {
  const QueuePerception(this.jobs);

  final List<Job> jobs;

  @override
  Component build(BuildContext context) {
    final time = context.watch<ObservationTime>();
    if (jobs.isEmpty) return const Fragment();
    return Node(
      'queue',
      children: <Component>[
        Field('waiting', jobs.length),
        Field('read_at', time.moment.toIso8601String()),
      ],
    );
  }
}
```

## Step by step

1. **Return a component that stays mounted.** Give it the object that holds your
   state, or a function that returns the state, and not a value taken from it. A
   value passed to its constructor is the value it shows for good.
2. **Move every read of state from `buildPerception()` into `build`.** Watch
   `ObservationTime` in the component that reads it. A component that watches
   nothing is built once and never again, so it would show its first reading at
   every observation.
3. **Delete `prepareForObservation()`.** Let the listener, the subscription or the
   poll loop put a change where `build` reads it, when the change happens.
4. **Delete `isPerceptionIdle()`.** Build `const Fragment()` when there is nothing
   to show. The host then leaves your namespace out, as before.
5. **Take the time from `ObservationTime`.** Its `moment` is when the observation
   began, and its `number` counts the observations of this host.

`build` stays synchronous. It reads, and it never waits, writes or does I/O.

## In a test

`PerceptionReader` is gone. Read through an `ObservationTree`, which is exported
by `package:leonard_contract/leonard_contract.dart` and by
`package:leonard_flutter/contract.dart`.

Before:

```dart
final reader = PerceptionReader();
expect(reader.read(extension.buildPerception()), {'waiting': 1});
reader.dispose();
```

After:

```dart
final tree = ObservationTree(
  sources: {'queue': extension.buildPerception},
  log: printOnFailure,
);
addTearDown(tree.dispose);

expect(tree.read(), isEmpty); // nothing to show yet
queue.add(job);
await pumpEventQueue();
expect(tree.read()['queue']!['waiting'], 1);
```

Keep one tree for the whole test and read it before and after a change. A test
that makes a new tree for each read cannot see a value that was read once for
good. An `ObservationTree` sends no exception on: it shows the failure in the
namespace's place and hands the message to `log`.

## When a component fails

An extension that fails is shown in place, and the host logs the error. It keeps
its tools and is never disabled, and the other extensions are not affected.

- When one part of your component failed, that part is a member `error-<n>` with
  a `message` and a `context`, and the rest keeps its `State`. So put a part that
  may fail in a component of its own.
- When the whole component failed, your fragment is
  `{"error": {"message": …, "context": …}}`. At the next observation the
  component is mounted fresh, so a `State` in it starts over. An earlier fragment
  of yours is never sent as the current one.

Where you took an absent namespace for a failure, read `error` in its fragment. A
namespace that is absent now has nothing to show.
