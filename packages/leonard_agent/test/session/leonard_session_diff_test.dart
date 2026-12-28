import 'package:leonard_agent/leonard_agent.dart';
import 'package:leonard_contract/leonard_contract.dart'
    show kLeonardProtocolVersion;
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';

class _FakeVmService extends VmService {
  _FakeVmService(this._handler) : super(const Stream<dynamic>.empty(), (_) {});

  final Future<Response> Function(
    String method,
    String? isolateId,
    Map<String, dynamic>? args,
  )
  _handler;

  String? lastMethod;
  Map<String, dynamic>? lastArgs;

  @override
  Future<Response> callServiceExtension(
    String method, {
    String? isolateId,
    Map<String, dynamic>? args,
  }) {
    lastMethod = method;
    lastArgs = args;
    return _handler(method, isolateId, args);
  }

  @override
  Future<void> dispose() async {}
}

Response _resp(Map<String, dynamic> json) {
  final Response r = Response();
  r.json = json;
  return r;
}

Map<String, dynamic> _bundleA() => <String, dynamic>{
  'document': <String, dynamic>{
    'core': <String, dynamic>{
      'semantics': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 1,
          'role': 'button',
          'label': 'A',
          'rect': <int>[0, 0, 10, 10],
        },
      ],
      'route_layers': <Object>[
        <String, dynamic>{'node': 1, 'name': 'Home'},
      ],
      'errors': const <Object>[],
    },
  },
  'stability': <String, dynamic>{
    'policy': 'action_relative',
    'terminated_by': 'idle',
    'duration_ms': 5,
    'framework_busy': <String, dynamic>{'anyBusy': false},
    'extensions_busy': const <Object>[],
  },
};

Map<String, dynamic> _bundleB() => <String, dynamic>{
  'document': <String, dynamic>{
    'core': <String, dynamic>{
      'semantics': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 1,
          'role': 'button',
          'label': 'B', // changed from A
          'rect': <int>[0, 0, 10, 10],
        },
        <String, dynamic>{
          'id': 2,
          'role': 'text',
          'rect': <int>[0, 20, 10, 30],
        },
      ],
      'route_layers': <Object>[
        <String, dynamic>{'node': 2, 'name': 'Details'},
      ],
      'errors': const <Object>[],
    },
  },
  'stability': <String, dynamic>{
    'policy': 'action_relative',
    'terminated_by': 'idle',
    'duration_ms': 8,
    'framework_busy': <String, dynamic>{'anyBusy': false},
    'extensions_busy': const <Object>[],
  },
};

Map<String, dynamic> _envelope(Map<String, dynamic> bundle) =>
    <String, dynamic>{'type': 'Observation', 'value': bundle};

void main() {
  group('LeonardSession.observeWithDiff', () {
    test('throws StateError before start()', () async {
      final _FakeVmService fake = _FakeVmService(
        (_, __, ___) async => _resp(<String, dynamic>{}),
      );
      final LeonardSession session = LeonardSession.forTest(
        VmServiceClient.forTest(fake, 'iso-1'),
      );
      await expectLater(session.observeWithDiff(), throwsA(isA<StateError>()));
    });

    test('first call diffs against Observation.empty() (all-added)', () async {
      int call = 0;
      final _FakeVmService fake = _FakeVmService((
        String method,
        String? iso,
        Map<String, dynamic>? args,
      ) async {
        call++;
        if (method == 'ext.leonard.core.handshake') {
          return _resp(<String, dynamic>{
            'protocolVersion': kLeonardProtocolVersion,
            'extensions': const <Object>[],
          });
        }
        return _resp(_envelope(_bundleA()));
      });
      final LeonardSession session = LeonardSession.forTest(
        VmServiceClient.forTest(fake, 'iso-1'),
      );
      await session.start('goal', const LeonardConfig());

      final ({Observation observation, ObservationDiff diff}) result =
          await session.observeWithDiff();

      expect(
        fake.lastMethod,
        equals('ext.leonard.core.get_stable_observation'),
      );
      expect(fake.lastArgs, containsPair('policy', 'action-relative'));
      expect(result.observation.core.nodes.keys, equals(<int>{1}));
      // First-turn: all current nodes appear as added; nothing removed.
      expect(
        result.diff.core.nodesAdded.map((SemanticsNode n) => n.id),
        equals(<int>[1]),
      );
      expect(result.diff.core.nodesRemoved, isEmpty);
      expect(result.diff.core.routeLayerChanges, hasLength(1));
      expect(call, greaterThanOrEqualTo(2)); // handshake + observation
    });

    test('second call diffs against the first call’s result', () async {
      int obsCall = 0;
      final _FakeVmService fake = _FakeVmService((
        String method,
        String? iso,
        Map<String, dynamic>? args,
      ) async {
        if (method == 'ext.leonard.core.handshake') {
          return _resp(<String, dynamic>{
            'protocolVersion': kLeonardProtocolVersion,
            'extensions': const <Object>[],
          });
        }
        obsCall++;
        return _resp(_envelope(obsCall == 1 ? _bundleA() : _bundleB()));
      });
      final LeonardSession session = LeonardSession.forTest(
        VmServiceClient.forTest(fake, 'iso-1'),
      );
      await session.start('goal', const LeonardConfig());

      await session.observeWithDiff(); // turn 1: stores _prev = A
      final ({Observation observation, ObservationDiff diff}) result =
          await session.observeWithDiff(); // turn 2: A -> B

      // Node 2 newly present, node 1 changed (label A -> B), nothing removed.
      expect(
        result.diff.core.nodesAdded.map((SemanticsNode n) => n.id),
        equals(<int>[2]),
      );
      expect(result.diff.core.nodesRemoved, isEmpty);
      expect(result.diff.core.nodesChanged, hasLength(1));
      expect(result.diff.core.nodesChanged.first.curr.id, equals(1));
      expect(result.diff.core.nodesChanged.first.prev.label, equals('A'));
      expect(result.diff.core.nodesChanged.first.curr.label, equals('B'));
      expect(result.diff.core.routeLayerChanges, hasLength(1));
      expect(
        result.diff.core.routeLayerChanges.first.previous,
        equals(const <RouteLayer>[RouteLayer(node: 1, name: 'Home')]),
      );
      expect(
        result.diff.core.routeLayerChanges.first.current,
        equals(const <RouteLayer>[RouteLayer(node: 2, name: 'Details')]),
      );
    });

    test('threads a non-default policy onto the wire', () async {
      final _FakeVmService fake = _FakeVmService((
        String method,
        String? iso,
        Map<String, dynamic>? args,
      ) async {
        if (method == 'ext.leonard.core.handshake') {
          return _resp(<String, dynamic>{
            'protocolVersion': kLeonardProtocolVersion,
            'extensions': const <Object>[],
          });
        }
        return _resp(_envelope(_bundleA()));
      });
      final LeonardSession session = LeonardSession.forTest(
        VmServiceClient.forTest(fake, 'iso-1'),
      );
      await session.start('goal', const LeonardConfig());

      await session.observeWithDiff(policy: StabilityPolicy.boundedStability);
      expect(fake.lastArgs, containsPair('policy', 'bounded-stability'));
    });
  });
}
