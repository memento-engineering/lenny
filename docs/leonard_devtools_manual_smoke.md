# Smoke — leonard_devtools panel

The provider/session UI half of the former lenny-ch8 manual smoke (old steps
4-9) is automated by
[`packages/leonard_cli/scenarios/leonard_devtools_panel.md`](../packages/leonard_cli/scenarios/leonard_devtools_panel.md).
`tool/run_panel_selfdrive_scenario.sh` starts the two-target
[`tool/run_panel_selfdrive.sh`](../tool/run_panel_selfdrive.sh) harness, attaches
the outer `leonard_cli` to the panel's debug DWDS connection, and has the panel
drive the real `sample_app` connection.

The scenario fills swift-infer provider settings from environment placeholders,
requires `OK (N models)`, enters the small goal, presses Start, opens Timeline,
opens a rendered `TurnRecord` and checks its Proposed action tool, then verifies
the Start button is enabled after Stop or natural SessionEnded. Its receipt
records the outer trajectory path, inner row index/tool, prompt-form state, and
a scan of captured trajectory/driver/harness output.

## Run the automated operator smoke

This is operator-invoked only: it needs Chrome, a sample-app device, and a live
provider. It is not a CI lane.

Close every browser tab on `localhost:9101` before a run. A stray tab with
`?dtdUri=null` makes every Leonard call time out.

```sh
export SWIFT_INFER_ENDPOINT='https://your-swift-infer-host'
export SWIFT_INFER_AGENT_TOKEN='your-runtime-token'
export SWIFT_INFER_MODEL='qwen3.8-27b-8bit' # required
export PANEL_SELFDRIVE_BEAD_ID='your-open-receipt-bead' # required
./tool/run_panel_selfdrive_scenario.sh macos
```

`SWIFT_INFER_MODEL` is the one name that pins both harnesses, and it has no
default. The script refuses to start if `PANEL_SELFDRIVE_MODEL_ID` is also set
to a different model. Use `qwen3.8-27b-8bit`: the run takes about 30 turns at
roughly 48 s each, inside the 30-minute wall clock. `qwen3.6-35b-a3b-8bit` does
not finish: it wanders and never presses Start.

`PANEL_SELFDRIVE_BEAD_ID` names the bead that gets the receipt. The script
refuses to start unless that bead is open or in progress.

The bearer token is read only from the environment. The committed scenario
contains `${SWIFT_INFER_AGENT_TOKEN}`, and the outer trajectory retains that
placeholder while the action boundary supplies the runtime value to the panel.

### When a run fails

Drive the panel yourself before blaming the model. The scenario script stops its
harness when it exits, so start the harness alone, in a shell with the same
exports:

```sh
./tool/run_panel_selfdrive.sh macos
```

It prints `PANEL_DWDS_URI=<ws-uri>` when the panel is ready. In a second shell,
set that value, observe the panel, and invoke one tool at a time, taking the
node id from the observation:

```sh
export PANEL_DWDS_URI='the ws:// URI the harness printed'
dart run packages/leonard_cli/bin/leonard_drive.dart observe --vm-uri "$PANEL_DWDS_URI"
dart run packages/leonard_cli/bin/leonard_drive.dart invoke --vm-uri "$PANEL_DWDS_URI" --tool core.tap --args '{"node_id":5}'
```

[`packages/leonard_cli/lib/assets/skills/drive-with-leonard/SKILL.md`](../packages/leonard_cli/lib/assets/skills/drive-with-leonard/SKILL.md)
documents this turn-by-turn observe and invoke loop and the core tool
arguments.

Then read the swift-infer telemetry for the errors the panel redacts:
`GET /v1/telemetry` on the swift-infer host, which needs an admin-scope token
and not the runtime token above.
[`.agents/skills/debug-inference/SKILL.md`](../.agents/skills/debug-inference/SKILL.md)
shows how to go from there to a single request.

## Manual remainder

1. Build the shipped extension with `tool/build_devtools_extension.sh` and open
   the real Leonard extension in Dart DevTools against a debug `sample_app`.
   This remains a release-bundle packaging check: the self-drive scenario uses
   `packages/leonard_devtools/dev/selfdrive_main.dart` under `flutter run`
   because the shipped dart2js release bundle is unattachable.
2. In Chrome DevTools, search the console after the automated run for the actual
   bearer-token/API-key values. The driver can scan its own trajectory and
   process logs, but it cannot observe the browser console. PASS requires no
   credential value there; append `DEVTOOLS_CONSOLE_SECRET_SCAN=clean` beside
   the scenario receipt in the notes of the bead that `PANEL_SELFDRIVE_BEAD_ID`
   names.

Provider-shape parity checks remain in
[`packages/leonard_devtools/MANUAL_TESTS.md`](../packages/leonard_devtools/MANUAL_TESTS.md).
