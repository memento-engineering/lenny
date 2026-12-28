# leonard_flutter

Host `WidgetsBinding` for Leonard.

A plain `leonard_flutter` dependency automatically discovers one Leonard
DevTools extension with Conversation, Timeline and Observation modes.
Observation shows the observation the agent reads, whole. It is asked for when
its tab opens and when a person refreshes it, and not in between. What it leaves
out, the types, keys and element ids of the mounted tree, comes as text from
`ext.leonard.core.dump_tree`. An adopter needs no dependency on
`leonard_devtools`.

## Usage

```dart
void main() => LeonardBinding.run(MyApp());

class MyApp implements LeonardApp {
  @override
  LeonardAppConfig build(LeonardAppContext ctx) {
    // Construct Router, ProviderContainer, Dio, etc. *here* — by the
    // time this callback runs, LeonardBinding has already claimed
    // the WidgetsBinding slot, so any WidgetsFlutterBinding.ensureInitialized()
    // call inside (e.g. from go_router 14.x) is an idempotent no-op.
    return LeonardAppConfig(
      extensions: <LeonardExtension>[/* extensions */],
      app: const MaterialApp(home: SizedBox.shrink()),
    );
  }
}
```

`LeonardBinding.run(app)` claims the `WidgetsBinding` slot first, then
hands an `LeonardAppContext` to `app.build(ctx)` and calls `runApp`
inside the binding's stability zone. Outside debug/profile (`kReleaseMode`),
no binding is installed and no extensions are registered, but `app.build` and
`runApp` still run.

The lower-level `LeonardBinding.ensureInitialized(extensions: [...])`
remains for tests, headless agents, and advanced cases that need to own
the install ordering themselves. It throws `StateError` if a foreign
`WidgetsBinding` (e.g. `IntegrationTestWidgetsFlutterBinding`) is already
installed.

## Native Android accessibility projection

When the same Flutter app is driven externally through Android's native
accessibility channel, `Semantics(identifier:)` is not a directly tappable
accessibility id. See [Selecting Flutter widgets through the native channel on
Android](../leonard_native/README.md#selecting-flutter-widgets-through-the-native-channel-on-android)
for the versioned engine fixture, projected tree, and
`NativeSelector.flutterIdentifier` convention.

## VM service extension namespace

`leonard_flutter` reserves `ext.leonard.*` for all
host- and extension-owned VM service extensions. Format:

    ext.leonard.<namespace>.<suffix>

- `<namespace>` is `core` for host-owned extensions, or an extension's
  `namespace` (matching `^[a-z][a-z0-9_]*$`).
- `<suffix>` is the extension's local name.

The host registers `ext.leonard.core.handshake` from
`LeonardBinding.ensureInitialized(...)`. The harness uses it to
confirm the binding is live and read protocol/version metadata.
Extensions register through `ExtensionContext`, which auto-prefixes.

In debug and profile mode the host also registers
`ext.leonard.core.get_stable_observation`, which answers with the observation,
and `ext.leonard.core.dump_tree`, which answers `{"tree": <text>}`: the mounted
observation tree as text, for a person who looks for a component's type, key or
element id. The text shows the tree as the last observation left it.

## DevTools panel

This package ships `extension/devtools/config.yaml` so any app that
transitively depends on `leonard_flutter` automatically surfaces
the **Leonard** tab in DevTools. The compiled web bundle lives at
`extension/devtools/build/` and is committed, so it ships in the published
package. After any change to `packages/leonard_devtools`, rebuild it from the
repo root with:

```sh
./tool/build_devtools_extension.sh
```

See `packages/leonard_devtools/README.md` for the full build
workflow.

To use the GitHub Copilot CLI or Codex as the panel's brain, run the
`leonard_acp` bridge beside your app; the steps are in the
[leonard_acp README](https://pub.dev/packages/leonard_acp).
