// packages/leonard_agent/test/vm_service/leonard_vm_service_fake_test.dart
/// Smoke tests for [LeonardVmServiceFake].
///
/// Confirms the three dispatch layers (handshake, observation, handler
/// table), the `calls` recording, and end-to-end integration with
/// [LeonardSession] + [ObservationPuller] — all under `dart test`
/// with no Flutter dependency.
library;

import 'package:leonard_agent/leonard_agent.dart'
    show LeonardConfig, LeonardSession, RouteLayer;
import 'package:leonard_agent/src/session/observation_puller.dart'
    show StabilityPolicy;
import 'package:leonard_contract/leonard_contract.dart'
    show kLeonardProtocolVersion;
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart' show RPCError;

import '../support/leonard_vm_service_fake.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

Map<String, dynamic> _handshake({
  String version = kLeonardProtocolVersion,
  List<dynamic> extensions = const <dynamic>[],
}) => <String, dynamic>{'protocolVersion': version, 'extensions': extensions};

Map<String, dynamic> _bundle({
  String layer = 'Login',
  List<Map<String, dynamic>> semantics = const <Map<String, dynamic>>[],
}) => <String, dynamic>{
  'document': <String, dynamic>{
    'core': <String, dynamic>{
      'semantics': semantics,
      'route_layers': <Map<String, dynamic>>[
        <String, dynamic>{'node': 1, 'name': layer},
      ],
      'errors': const <dynamic>[],
    },
  },
  'stability': <String, dynamic>{'policy': 'action_relative', 'reason': 'idle'},
};

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('LeonardVmServiceFake — dispatch', () {
    test('handshake returns handshakeResponse verbatim', () async {
      final fake = LeonardVmServiceFake(
        handshakeResponse: _handshake(version: 'x'),
      );
      final r = await fake.callServiceExtension('ext.leonard.core.handshake');
      expect(r.json!['protocolVersion'], 'x');
      expect(fake.calls, hasLength(1));
      expect(fake.calls.single.method, 'ext.leonard.core.handshake');
    });

    test('observation returns {type: Observation, value: bundle}', () async {
      final fake = LeonardVmServiceFake(
        handshakeResponse: _handshake(),
        observationBundle: _bundle(layer: 'Home'),
      );
      final r = await fake.callServiceExtension(
        'ext.leonard.core.get_stable_observation',
        args: <String, dynamic>{'policy': 'action-relative'},
      );
      expect(r.json!['type'], 'Observation');
      final Map<String, dynamic> value = (r.json!['value'] as Map)
          .cast<String, dynamic>();
      final Map<String, dynamic> document = (value['document'] as Map)
          .cast<String, dynamic>();
      expect((document['core'] as Map)['route_layers'], <Object>[
        <String, dynamic>{'node': 1, 'name': 'Home'},
      ]);
    });

    test('observation throws RPCError(-32601) when bundle is null', () async {
      final fake = LeonardVmServiceFake(
        handshakeResponse: _handshake(),
        // no observationBundle
      );
      await expectLater(
        fake.callServiceExtension('ext.leonard.core.get_stable_observation'),
        throwsA(isA<RPCError>().having((e) => e.code, 'code', -32601)),
      );
    });

    test('handler table routes arbitrary extension', () async {
      final fake = LeonardVmServiceFake(
        handshakeResponse: _handshake(),
        handlers:
            <
              String,
              Future<Map<String, dynamic>> Function(Map<String, dynamic>?)
            >{
              'ext.leonard.router.navigate': (args) async => <String, dynamic>{
                'ok': true,
                'value': args?['route_name'],
              },
            },
      );
      final r = await fake.callServiceExtension(
        'ext.leonard.router.navigate',
        args: <String, dynamic>{'route_name': '"settings"'},
      );
      expect(r.json!['ok'], true);
      expect(r.json!['value'], '"settings"');
    });

    test('unknown method throws RPCError(-32601)', () async {
      final fake = LeonardVmServiceFake(handshakeResponse: _handshake());
      await expectLater(
        fake.callServiceExtension('ext.leonard.core.unknown'),
        throwsA(isA<RPCError>().having((e) => e.code, 'code', -32601)),
      );
    });

    test('calls list records every invocation in order', () async {
      final fake = LeonardVmServiceFake(
        handshakeResponse: _handshake(),
        observationBundle: _bundle(),
      );
      await fake.callServiceExtension('ext.leonard.core.handshake');
      await fake.callServiceExtension(
        'ext.leonard.core.get_stable_observation',
        isolateId: 'iso-1',
        args: <String, dynamic>{'policy': 'action-relative'},
      );
      expect(fake.calls, hasLength(2));
      expect(fake.calls[0].method, 'ext.leonard.core.handshake');
      expect(fake.calls[1].isolateId, 'iso-1');
      expect(fake.calls[1].args?['policy'], 'action-relative');
    });
  });

  group('LeonardVmServiceFake — LeonardSession integration', () {
    test('session.start() succeeds and handshake is populated', () async {
      final fake = LeonardVmServiceFake(
        handshakeResponse: _handshake(
          extensions: <dynamic>[
            <String, dynamic>{
              'namespace': 'router',
              'tools': <String>['navigate'],
            },
          ],
        ),
      );
      final session = LeonardSession.fromVmService(fake, 'isolate-0');
      await session.start('test goal', const LeonardConfig());
      expect(session.handshake.contractVersion, kLeonardProtocolVersion);
      expect(session.handshake.extensions, hasLength(1));
      expect(session.handshake.extensions.first.namespace, 'router');
      await session.end();
    });

    test(
      'session.pullObservation() decodes bundle into typed Observation',
      () async {
        final fake = LeonardVmServiceFake(
          handshakeResponse: _handshake(),
          observationBundle: _bundle(
            semantics: <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 1,
                'role': 'textfield',
                'label': 'Email',
                'rect': <int>[0, 0, 100, 40],
              },
              <String, dynamic>{
                'id': 2,
                'role': 'button',
                'label': 'Sign in',
                'rect': <int>[0, 50, 100, 90],
              },
            ],
          ),
        );
        final session = LeonardSession.fromVmService(fake, 'isolate-0');
        await session.start('test goal', const LeonardConfig());
        try {
          final obs = await session.pullObservation(
            policy: StabilityPolicy.actionRelative,
          );
          expect(obs.core.routeLayers, const <RouteLayer>[
            RouteLayer(node: 1, name: 'Login'),
          ]);
          expect(obs.core.nodes.length, 2);
          expect(obs.core.nodes.keys.toSet(), <int>{1, 2});
        } finally {
          await session.end();
        }
      },
    );
  });
}
