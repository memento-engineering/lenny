# leonard_contract

The pure-Dart extension contract for Leonard — the Flutter-free types a host
implements and exposes, so a Flutter binding (`leonard_flutter`) and a
non-Flutter VM-service host (`leonard_host`) build on identical contracts.

Contains:

- `LeonardExtension` / `LeonardTool` — the extension + tool authoring contract.
- `PerceptionExtension` — the observation mixin
  (`buildPerception() -> Component`), built on `genesis_tree`.
- `ObservationTree` — keeps the components of a host's extensions mounted and
  reads each into an observation fragment. `dumpTree()` gives the mounted tree as
  text, which both hosts serve as `ext.leonard.core.dump_tree`.
  `ObservationClock` and `ObservationTime` tell a component which observation is
  being made, and when.
- `ExtensionRegistry` — extension lifecycle dispatch, the handshake manifest,
  and tool merging.
- `dispatchToolToEnvelope` / `decodeServiceExtensionParams` — VM-service
  dispatch helpers.

A host calls `buildPerception()` once and keeps the component mounted. The
component's `build` is a **synchronous** read of state kept current by an
out-of-band watcher — never make it async. It builds `const Fragment()` when there
is nothing to show, and it watches `ObservationTime` to be built at each
observation.

```dart
class ExampleExtension extends LeonardExtension with PerceptionExtension {
  @override
  Component buildPerception() => const ExamplePerception();

  // Remaining LeonardExtension members omitted.
}
```

Extensions written against the deprecated Genesis `Seed` typedef remain
source-compatible because it is an identity-preserving alias for `Component`.
New code should use the canonical spelling.

Pre-1.0 and experimental; APIs may change before 1.0.
