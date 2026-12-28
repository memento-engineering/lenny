/// End-to-end observation-fixture flow test.
///
/// Proves that when [LeonardVmServiceFake] is constructed with a scripted
/// observation bundle, the agent-side [LeonardSession]'s observation pull
/// returns a typed [Observation] whose contents reflect the bundle —
/// `route_layers` maps to `core.routeLayers`, `semantics` entries map into
/// `core.nodes`, and the `Observation.toJson()` shape that
/// `AgentDogfoodHarness` records on each turn carries `node_count > 0`
/// and the fixture's route layers under `core`.
///
/// Replaces the Flutter-dependent `BindingVmServiceFake` variant.
/// This file no longer imports `package:leonard_flutter`,
/// `package:flutter_test`, or `dart:ui`. The test runs under `dart test`.
///
/// Why not drive the full [AgentDogfoodHarness.run] loop here: a successful
/// turn requires a working swift-infer provider. Asserting at the
/// [LeonardSession] seam — the same `pullObservation` call the LoopDriver
/// makes inside `_runTurnInner` step 1+2+3 — is the authoritative regression:
/// it proves the fixture flows from the fake through the agent's wire decode
/// all the way to the `core.routeLayers` / `core.nodes` shape.
library;

import 'package:leonard_agent/leonard_agent.dart';
import 'package:leonard_contract/leonard_contract.dart'
    show kLeonardProtocolVersion;
import 'package:test/test.dart';

import '../support/leonard_vm_service_fake.dart';

// ---------------------------------------------------------------------------
// Shared fixture data
// ---------------------------------------------------------------------------

const Map<String, dynamic> _kHandshake = <String, dynamic>{
  'protocolVersion': kLeonardProtocolVersion,
  'extensions': <dynamic>[],
};

/// The fixture body as the binding sends it: one `document` with the core's
/// fragment under `core`, and `stability` beside it. This is the
/// shape `Observation.fromWire` consumes; [LeonardVmServiceFake]
/// returns it verbatim under the `{type: 'Observation', value: <body>}`
/// envelope — the same contract previously held by `BindingVmServiceFake`.
const Map<String, dynamic> _kFixtureBody = <String, dynamic>{
  'document': <String, dynamic>{
    'core': <String, dynamic>{
      'semantics': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 1,
          'role': 'textfield',
          'label': 'Email',
          'rect': <int>[0, 0, 100, 40],
        },
        <String, dynamic>{
          'id': 2,
          'role': 'textfield',
          'label': 'Password',
          'rect': <int>[0, 50, 100, 90],
        },
        <String, dynamic>{
          'id': 3,
          'role': 'button',
          'label': 'Sign in',
          'rect': <int>[0, 100, 100, 140],
        },
      ],
      'route_layers': <Map<String, dynamic>>[
        <String, dynamic>{'node': 1, 'name': 'Login'},
      ],
      'errors': <Map<String, dynamic>>[],
    },
  },
  'stability': <String, dynamic>{'policy': 'action_relative', 'reason': 'idle'},
};

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  test('observation pulled through session reflects fixture: '
      'non-empty route layers and semantics nodes', () async {
    final LeonardVmServiceFake fake = LeonardVmServiceFake(
      handshakeResponse: _kHandshake,
      observationBundle: _kFixtureBody,
    );
    final LeonardSession session = LeonardSession.fromVmService(
      fake,
      'isolate-0',
    );
    await session.start('sign in', const LeonardConfig());
    try {
      final Observation curr = await session.pullObservation(
        policy: StabilityPolicy.actionRelative,
      );

      // Typed observation: the fixture's `route_layers` and `semantics`
      // round-tripped into the agent's CoreFragment.
      expect(curr.core.routeLayers, const <RouteLayer>[
        RouteLayer(node: 1, name: 'Login'),
      ], reason: 'fixture `route_layers` must surface as core.routeLayers');
      expect(
        curr.core.nodes.length,
        3,
        reason:
            'fixture `semantics` entries must map into '
            'core.nodes keyed by id',
      );
      expect(curr.core.nodes.keys.toSet(), <int>{1, 2, 3});
      expect(curr.core.nodes[3]!.label, 'Sign in');

      // `Observation.toJson()` is exactly what `TurnRecord.observation`
      // carries on a successful turn and what
      // `_observationSummary(t)` reads from. Assert the shape the
      // dogfood trace's `observation_summary` projects.
      final Map<String, dynamic> obs = curr.toJson();
      final Map<String, dynamic> core = (obs['core'] as Map)
          .cast<String, dynamic>();
      expect(core['routeLayers'], <Object>[
        <String, dynamic>{'node': 1, 'name': 'Login'},
      ]);
      // `CoreFragment.toJson` serialises nodes as a Map keyed by
      // node-id strings; `_observationSummary` counts Map entries.
      final Map<String, dynamic> nodes = (core['nodes'] as Map)
          .cast<String, dynamic>();
      expect(
        nodes.length,
        3,
        reason:
            'observation_summary.node_count would be 3 — '
            'matching the fixture',
      );
    } finally {
      await session.end();
    }
  });
}
