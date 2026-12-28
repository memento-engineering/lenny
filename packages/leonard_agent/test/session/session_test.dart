import 'dart:async';
import 'dart:convert';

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

  bool disposed = false;

  @override
  Future<Response> callServiceExtension(
    String method, {
    String? isolateId,
    Map<String, dynamic>? args,
  }) => _handler(method, isolateId, args);

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

Response _resp(Map<String, dynamic> json) {
  final r = Response();
  r.json = json;
  return r;
}

VmServiceClient _clientWith(
  Future<Response> Function(
    String method,
    String? isolateId,
    Map<String, dynamic>? args,
  )
  handler,
) {
  return VmServiceClient.forTest(_FakeVmService(handler), 'iso-test');
}

VmServiceClient _handshakeOnlyClient({
  String contractVersion = kLeonardProtocolVersion,
  List<Map<String, dynamic>> extensions = const <Map<String, dynamic>>[],
}) {
  return _clientWith((method, iso, args) async {
    if (method == 'ext.leonard.core.handshake') {
      return _resp(<String, dynamic>{
        'protocolVersion': contractVersion,
        'extensions': extensions,
      });
    }
    return _resp(<String, dynamic>{});
  });
}

/// A whole reply whose value encodes to between 100,000 and 131,072 bytes.
Map<String, dynamic> _largeReply() {
  final Map<String, dynamic> value = <String, dynamic>{
    'document': <String, dynamic>{
      'core': <String, dynamic>{
        'semantics': <Map<String, dynamic>>[
          for (int i = 0; i < 700; i++)
            <String, dynamic>{
              'id': i,
              'role': 'text',
              'label': 'record $i ${'x' * 90}',
              'rect': <int>[0, i, 100, i + 1],
            },
        ],
        'route_layers': <Object>[],
        'errors': <Object>[],
      },
    },
    'stability': <String, dynamic>{
      'policy': 'action_relative',
      'terminated_by': 'idle',
      'duration_ms': 1,
      'framework_busy': <String, dynamic>{'anyBusy': false},
      'extensions_busy': <Object>[],
    },
  };
  expect(
    utf8.encode(jsonEncode(value)).length,
    inInclusiveRange(100000, 131072),
  );
  return <String, dynamic>{'type': 'Observation', 'value': value};
}

/// A client that answers each observation with [_largeReply] and records the
/// arguments of each observation call in [observationArgs].
VmServiceClient _largeReplyClient([
  List<Map<String, dynamic>?>? observationArgs,
]) => _clientWith((method, iso, args) async {
  if (method == 'ext.leonard.core.handshake') {
    return _resp(<String, dynamic>{
      'protocolVersion': kLeonardProtocolVersion,
      'extensions': <Map<String, dynamic>>[],
    });
  }
  observationArgs?.add(args);
  return _resp(_largeReply());
});

void main() {
  group('LeonardSession.start', () {
    test('start performs handshake and emits SessionStarted', () async {
      final session = LeonardSession.forTest(
        _handshakeOnlyClient(
          extensions: <Map<String, dynamic>>[
            <String, dynamic>{
              'namespace': 'router',
              'tools': <String>['router.go'],
            },
          ],
        ),
      );
      final firstEvent = session.progress.first;

      await session.start('login', const LeonardConfig());

      expect(session.handshake.contractVersion, kLeonardProtocolVersion);
      expect(session.handshake.extensions.first.namespace, equals('router'));

      final event = await firstEvent.timeout(const Duration(seconds: 1));
      expect(event, isA<SessionStarted>());
      expect((event as SessionStarted).goal, equals('login'));
    });

    test('double-start throws StateError', () async {
      final session = LeonardSession.forTest(_handshakeOnlyClient());
      await session.start('first', const LeonardConfig());

      await expectLater(
        session.start('second', const LeonardConfig()),
        throwsA(isA<StateError>()),
      );
    });

    test('handshake getter throws before start()', () {
      final session = LeonardSession.forTest(_handshakeOnlyClient());
      expect(() => session.handshake, throwsA(isA<StateError>()));
    });
  });

  group('LeonardSession.observe / act', () {
    test('observe before start throws StateError', () async {
      final session = LeonardSession.forTest(_handshakeOnlyClient());
      await expectLater(session.observe(), throwsA(isA<StateError>()));
    });

    test('act before start throws StateError', () async {
      final session = LeonardSession.forTest(_handshakeOnlyClient());
      await expectLater(
        session.act(const <String, dynamic>{
          'name': 'router.go',
          'args': <String, dynamic>{},
        }),
        throwsA(isA<StateError>()),
      );
    });

    test('observe delegates to the puller after start', () async {
      String? lastMethod;
      Map<String, dynamic>? lastArgs;
      final client = _clientWith((method, iso, args) async {
        lastMethod = method;
        lastArgs = args;
        if (method == 'ext.leonard.core.handshake') {
          return _resp(<String, dynamic>{
            'protocolVersion': kLeonardProtocolVersion,
            'extensions': <Map<String, dynamic>>[],
          });
        }
        // get_stable_observation — return a minimally-valid bundle.
        return _resp(<String, dynamic>{
          'type': 'Observation',
          'value': <String, dynamic>{
            'document': <String, dynamic>{
              'core': <String, dynamic>{
                'semantics': const <Object>[],
                'route_layers': const <Object>[
                  <String, dynamic>{'node': 1, 'name': 'Home'},
                ],
                'errors': const <Object>[],
              },
            },
            'stability': <String, dynamic>{
              'policy': 'action_relative',
              'terminated_by': 'idle',
              'duration_ms': 1,
              'framework_busy': <String, dynamic>{'anyBusy': false},
              'extensions_busy': const <Object>[],
            },
          },
        });
      });
      final session = LeonardSession.forTest(client);
      await session.start('goal', const LeonardConfig());

      final Observation obs = await session.observe();
      expect(lastMethod, equals('ext.leonard.core.get_stable_observation'));
      expect(lastArgs, containsPair('policy', 'action-relative'));
      expect(obs.core.routeLayers, const <RouteLayer>[
        RouteLayer(node: 1, name: 'Home'),
      ]);
      expect(obs.stability.terminatedBy, equals('idle'));
    });

    test(
      'raw probe and observations share the pinned budgeted client',
      () async {
        final List<
          ({String method, String? isolateId, Map<String, dynamic>? args})
        >
        calls =
            <
              ({String method, String? isolateId, Map<String, dynamic>? args})
            >[];
        final client = _clientWith((method, iso, args) async {
          calls.add((method: method, isolateId: iso, args: args));
          if (method == 'ext.leonard.core.handshake') {
            return _resp(<String, dynamic>{
              'protocolVersion': kLeonardProtocolVersion,
              'extensions': <Map<String, dynamic>>[],
            });
          }
          return _resp(<String, dynamic>{
            'type': 'Response',
            'value': <String, dynamic>{
              'document': <String, dynamic>{
                'core': <String, dynamic>{
                  'semantics': <Object>[],
                  'errors': <Object>[],
                },
              },
              'stability': <String, dynamic>{
                'policy': 'action_relative',
                'terminated_by': 'idle',
                'duration_ms': 1,
                'framework_busy': <String, dynamic>{'anyBusy': false},
                'extensions_busy': <Object>[],
              },
            },
          });
        });
        final session = LeonardSession.forTest(client);
        await session.start(
          'goal',
          const LeonardConfig(coreBudgetBytes: 131072),
        );

        final Map<String, Object?> probe = await session.captureRawProbe();
        await session.observe();

        expect(probe['isolate_id'], 'iso-test');
        expect(probe['handshake'], <String, dynamic>{
          'protocolVersion': kLeonardProtocolVersion,
          'extensions': <Map<String, dynamic>>[],
        });
        expect(
          (probe['observation']! as Map<String, dynamic>)['value'],
          isA<Map<String, dynamic>>(),
        );
        final observationCalls = calls.where(
          (call) => call.method == 'ext.leonard.core.get_stable_observation',
        );
        expect(observationCalls, hasLength(2));
        for (final call in observationCalls) {
          expect(call.isolateId, 'iso-test');
          expect(call.args, isNot(contains('coreBudgetBytes')));
        }

        final invalid = LeonardSession.forTest(_handshakeOnlyClient());
        await expectLater(
          invalid.start('goal', const LeonardConfig(coreBudgetBytes: 0)),
          throwsArgumentError,
        );
      },
    );

    test('a raised core budget types a large reply whole and stays off the '
        'wire', () async {
      final List<Map<String, dynamic>?> args = <Map<String, dynamic>?>[];
      final raised = LeonardSession.forTest(_largeReplyClient(args));
      await raised.start('goal', const LeonardConfig(coreBudgetBytes: 131072));

      final Observation whole = await raised.observe();
      final Observation pulled = await raised.pullObservation();
      final ({Observation observation, ObservationDiff diff}) diffed =
          await raised.observeWithDiff();

      for (final Observation o in <Observation>[
        whole,
        pulled,
        diffed.observation,
      ]) {
        expect(o.core.nodes, hasLength(700));
      }
      expect(args, hasLength(3));
      for (final Map<String, dynamic>? a in args) {
        expect(a, isNot(contains('coreBudgetBytes')));
      }

      // The same reply loses nodes under the default budget, so the setting is
      // what kept them.
      final byDefault = LeonardSession.forTest(_largeReplyClient());
      await byDefault.start('goal', const LeonardConfig());
      final Observation cut = await byDefault.observe();
      expect(cut.core.nodes, isNotEmpty);
      expect(cut.core.nodes.length, lessThan(700));
    });

    test('extensions share the budget over the namespaces of the '
        'handshake', () async {
      final Map<String, dynamic> fragment = <String, dynamic>{'v': 'x' * 900};
      final session = LeonardSession.forTest(
        _clientWith((method, iso, args) async {
          if (method == 'ext.leonard.core.handshake') {
            return _resp(<String, dynamic>{
              'protocolVersion': kLeonardProtocolVersion,
              'extensions': <Map<String, dynamic>>[
                for (final String ns in <String>['core', 'a', 'b', 'c'])
                  <String, dynamic>{'namespace': ns, 'tools': <String>[]},
              ],
            });
          }
          return _resp(<String, dynamic>{
            'type': 'Observation',
            'value': <String, dynamic>{
              'document': <String, dynamic>{
                'core': <String, dynamic>{'semantics': <Object>[]},
                for (final String ns in <String>['a', 'b', 'c']) ns: fragment,
              },
            },
          });
        }),
      );
      await session.start('goal', const LeonardConfig());

      final Observation observation = await session.observe();

      // Four namespaces share 2,048 bytes. An extension the puller was not told
      // of would have the 1,024-byte default, which holds this fragment whole.
      for (final String ns in <String>['a', 'b', 'c']) {
        final Object data = observation.extensions[ns]!.data;
        expect(data, containsPair('_truncated', true), reason: ns);
        expect(data, containsPair('budgetBytes', 512), reason: ns);
      }
    });

    test('the raw probe holds a whole reply', () async {
      final session = LeonardSession.forTest(_largeReplyClient());
      await session.start('goal', const LeonardConfig());

      final Map<String, Object?> probe = await session.captureRawProbe();

      expect(probe['observation'], _largeReply());
    });

    test('act delegates to the client after start', () async {
      String? lastMethod;
      Map<String, dynamic>? lastArgs;
      final client = _clientWith((method, iso, args) async {
        lastMethod = method;
        lastArgs = args;
        if (method == 'ext.leonard.core.handshake') {
          return _resp(<String, dynamic>{
            'protocolVersion': kLeonardProtocolVersion,
            'extensions': <Map<String, dynamic>>[],
          });
        }
        return _resp(<String, dynamic>{'ok': true});
      });
      final session = LeonardSession.forTest(client);
      await session.start('goal', const LeonardConfig());

      final act = await session.act(const <String, dynamic>{
        'name': 'router.go',
        'args': <String, dynamic>{'route': '/home'},
      });
      expect(lastMethod, equals('ext.leonard.router.go'));
      // Args go on the wire JSON-encoded per value so the binding's
      // `_tryDecode` round-trips them.
      expect(lastArgs?['route'], equals('"/home"'));
      expect(act, equals(<String, dynamic>{'ok': true}));
    });
  });

  group('LeonardSession.disableExtension', () {
    test('disableExtension records and emits ExtensionAutoDisabled', () async {
      final session = LeonardSession.forTest(_handshakeOnlyClient());
      final events = <SessionProgressEvent>[];
      final sub = session.progress.listen(events.add);

      session.disableExtension('foo', 'timeout');

      // Allow stream microtask to flush.
      await Future<void>.delayed(Duration.zero);

      expect(session.disabledExtensions, contains('foo'));
      expect(events, hasLength(1));
      expect(events.first, isA<ExtensionAutoDisabled>());
      expect((events.first as ExtensionAutoDisabled).namespace, equals('foo'));
      expect((events.first as ExtensionAutoDisabled).reason, equals('timeout'));

      await sub.cancel();
    });

    test('disabledExtensions is unmodifiable', () {
      final session = LeonardSession.forTest(_handshakeOnlyClient());
      session.disableExtension('foo', 'r');
      expect(
        () => session.disabledExtensions.add('bar'),
        throwsUnsupportedError,
      );
    });
  });

  group('LeonardSession.turnEvents', () {
    test('turnEvents broadcasts and closes', () async {
      final session = LeonardSession.forTest(_handshakeOnlyClient());
      await session.start('g', const LeonardConfig());
      final got = <TurnEvent>[];
      final sub = session.turnEvents.listen(got.add);

      session.emitTurnEvent(
        const TurnActionDecided(1, 'core.tap', <String, dynamic>{'node_id': 7}),
      );
      session.emitTurnEvent(const TurnValidation(1, true, null));

      await Future<void>.delayed(Duration.zero);
      await session.end();
      await sub.cancel();

      expect(got, hasLength(2));
      expect(got.first, isA<TurnActionDecided>());
      expect((got.first as TurnActionDecided).toolName, equals('core.tap'));
      expect(got.last, isA<TurnValidation>());
    });

    test('emitTurnEvent after end is a no-op', () async {
      final session = LeonardSession.forTest(_handshakeOnlyClient());
      await session.start('g', const LeonardConfig());
      await session.end();

      // Must not throw.
      session.emitTurnEvent(const TurnComplete(0));
    });
  });

  group('LeonardSession.end', () {
    test('end emits SessionEnded and disposes the client', () async {
      final fake = _FakeVmService(
        (method, iso, args) async => _resp(<String, dynamic>{
          'protocolVersion': kLeonardProtocolVersion,
          'extensions': <Map<String, dynamic>>[],
        }),
      );
      final client = VmServiceClient.forTest(fake, 'iso-1');
      final session = LeonardSession.forTest(client);
      final events = <SessionProgressEvent>[];
      final sub = session.progress.listen(events.add);

      await session.start('g', const LeonardConfig());
      await session.end();

      expect(events.whereType<SessionStarted>(), hasLength(1));
      expect(events.whereType<SessionEnded>(), hasLength(1));
      expect(fake.disposed, isTrue);

      await sub.cancel();
    });

    test('end is a no-op when start never ran', () async {
      final fake = _FakeVmService(
        (method, iso, args) async => _resp(<String, dynamic>{}),
      );
      final client = VmServiceClient.forTest(fake, 'iso-1');
      final session = LeonardSession.forTest(client);
      final events = <SessionProgressEvent>[];
      final sub = session.progress.listen(events.add);

      await session.end();
      await Future<void>.delayed(Duration.zero);

      expect(events, isEmpty);
      expect(fake.disposed, isTrue);
      await sub.cancel();
    });
  });
}
