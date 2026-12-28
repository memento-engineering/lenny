# Changelog

## Unreleased

- **Breaking:** the diagnostics tree is gone, and a host gives its tree as text.
  The third tab is Observation in place of Diagnostics. It shows the observation
  the agent reads, whole, and asks for what changed at each refresh. A refresh
  keeps the selection and the open branches. One that fails keeps the tree and
  shows the error beside it. The panel needs a host that names the revision of an
  observation, and cannot read an older one.
  Migration: use `ObservationPanel`, `ObservationPanelController`,
  `ObservationPanelState`, `ObservationLoader` and `ObservationTreeView`. They
  take the place of `DiagnosticsPanel`, `DiagnosticsPanelController`,
  `DiagnosticsPanelState` with `DiagnosticsLoading`, `DiagnosticsLoaded` and
  `DiagnosticsFailed`, `DiagnosticsSnapshotLoader`, `decodeDiagnosticsSnapshot`,
  `TreeSnapshotView`, `diagnosticsPropertyValue`, `diagnosticsLevelIcon` and
  `diagnosticsLevelColor`, which are removed. `genesis_foundation` is no longer
  a dependency.

## 0.4.1

- Fix: the `acp` provider never found a host on current SDKs. The panel
  looked for the DTD service `leonard.acp`, and the Dart Tooling Daemon in
  Dart 3.12 rejects a dotted service name (error 113), so `leonard_acp`'s
  bridge could not register it. The service is now `leonard_acp` and its
  thinking stream `leonard_acp.thinking`. This panel needs `leonard_acp`
  0.2.2 or later as its bridge.

## 0.4.0

Stable promotion of `0.4.0-dev.2`: the same content, published on the stable rung on Nico's promotion call (2026-10-15), after the Android (Pixel 7a), iOS 26.5 simulator and macOS live suites passed. The prerelease entries below carry the full list.

## 0.4.0-dev.2

- Render and construct diagnostics nodes through `TreeNode.componentType`.
  Diagnostics contract 1 continues to decode and encode the literal
  `seedType` JSON key.
- Require `genesis_foundation ^0.3.0`, `leonard_contract ^0.3.0-dev.1`, and
  `leonard_agent ^0.3.2-dev.2`.

## 0.4.0-dev.1

- Breaking: `ProviderConfig` no longer has `baseUrl` or `headersFor`; they
  moved to the new `HttpProviderConfig` (swift-infer, anthropic, openai), since
  the ACP provider has no HTTP endpoint. `ModelCatalog.fetch` now takes an
  `HttpProviderConfig`. Migration: match `HttpProviderConfig` before reading
  `baseUrl`/`headersFor` or calling `fetch`; `AcpUiConfig` resolves its models
  through the Dart Tooling Daemon.
- Add model-provider sessions over the Dart Tooling Daemon: the prompt panel
  can select an ACP harness and its models.
- Fix: on a panel with no stored provider config, the Model picker now loads
  from the default swift-infer config the settings form shows. It stayed empty
  while Test connection reported OK, and Start silently did nothing.
- Fix: the Timeline replays the session's records to a listener that attaches
  late, so opening the tab after a run no longer shows "Waiting for trajectory
  records..." for the whole session.
- The panel's "Wall-clock budget" and "Max turns" fields now take effect
  (requires `leonard_agent` ^0.3.2-dev.1, which also stops the panel listing
  `core` tools twice).

## 0.3.0

Promotes `0.3.0-rc.1` to stable. The candidate's full change list is under that
entry below.

- **Breaking: requires `leonard_agent ^0.3.0`.** Migration: move the
  `leonard_agent` constraint to `^0.3.0`. This package consumes
  `SwiftInferReasoningEffort`, `defaultSwiftInferOptions` and
  `SwiftInferChatOptions.reasoningEffort`, which exist only from that version.
- Fix: the prompt panel carries the handshake's device tool descriptors into the
  driver's tool set (lenny#123).

## 0.3.0-rc.1

- Require `leonard_agent ^0.3.0-rc.1`. This package uses the borrowed
  `VmServiceClient.fromVmService` path, which is unchanged, but it also consumes
  `SwiftInferReasoningEffort`, `defaultSwiftInferOptions` and
  `SwiftInferChatOptions.reasoningEffort`, which exist only from that version.
- Fix: the panel retains durable self-drive session markers. A monotonic
  generation is persisted beside terminal run status and the pair renders in the
  visible status chip, so an inner run that completes between two observations
  stays detectable.
- Fix: the browser-only direct OpenAI provider choice is disabled, with a
  proxy-oriented explanation in its place; persisted proxy configurations remain
  editable.
- Raise the `leonard_contract` floor to `^0.2.2`.

## 0.2.1

- feat: diagnostics tree inspector panel. The single shipped extension now
  presents Conversation and Diagnostics modes; Diagnostics renders Genesis
  diagnostics contract 1, loaded on demand over the existing DevTools VM
  connection via `ext.leonard.core.get_diagnostics_tree` — only while the
  panel is open. Apps need only a plain `leonard_flutter` dependency; no
  adopter dependency on `leonard_devtools` or `genesis_foundation` is
  required.

## 0.2.0

- Breaking: the DevTools extension probes and consumes `ext.leonard.*`
  extensions (protocol version 2); requires an app on `leonard_agent` 0.2.0.

## 0.1.1

- Provider construction moves to the `DartanticModelProvider` seam (the agent's
  unified backend factory).
- Fix: a run-level provider/HTTP failure no longer crashes the panel. The
  session run future now surfaces a terminal error status instead of escaping
  its `unawaited` wrapper as an unhandled async error (which previously took
  down the whole DevTools extension when, e.g., the model request threw).

## 0.1.0

Initial release.
