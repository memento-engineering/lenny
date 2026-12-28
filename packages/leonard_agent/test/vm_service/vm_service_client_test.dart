import 'package:leonard_agent/leonard_agent.dart';
import 'package:leonard_contract/leonard_contract.dart'
    show kLeonardProtocolVersion;
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';

/// Hand-rolled fake — overrides only [callServiceExtension].
class _FakeVmService extends VmService {
  _FakeVmService(this._handler) : super(const Stream<dynamic>.empty(), (_) {});

  final Future<Response> Function(
    String method,
    String? isolateId,
    Map<String, dynamic>? args,
  )
  _handler;

  int callCount = 0;
  String? lastMethod;
  String? lastIsolateId;
  Map<String, dynamic>? lastArgs;

  @override
  Future<Response> callServiceExtension(
    String method, {
    String? isolateId,
    Map<String, dynamic>? args,
  }) {
    callCount++;
    lastMethod = method;
    lastIsolateId = isolateId;
    lastArgs = args;
    return _handler(method, isolateId, args);
  }

  @override
  Future<void> dispose() async {}
}

Response _resp(Map<String, dynamic> json) {
  final r = Response();
  r.json = json;
  return r;
}

void main() {
  group('VmServiceClient.handshake', () {
    test(
      'decodes protocolVersion and schema-bearing extension manifest',
      () async {
        const Map<String, dynamic> tapSchema = <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'node_id': <String, dynamic>{'type': 'integer'},
          },
          'required': <String>['node_id'],
          'additionalProperties': false,
        };
        final fake = _FakeVmService(
          (method, iso, args) async => _resp(<String, dynamic>{
            'protocolVersion': kLeonardProtocolVersion,
            'bindingType': 'LeonardBinding',
            'flutterMode': 'debug',
            'extensionCount': 1,
            'extensions': <Map<String, dynamic>>[
              <String, dynamic>{
                'namespace': 'core',
                'tools': <String>['tap'],
                'toolDescriptors': <Object?>[
                  <String, dynamic>{
                    'name': 'tap',
                    'description': 'Tap a semantics node.',
                    'inputSchema': tapSchema,
                  },
                  <String, dynamic>{
                    'name': 'unadvertised',
                    'description': 'Must be ignored.',
                    'inputSchema': <String, dynamic>{'type': 'object'},
                  },
                  <String, dynamic>{
                    'name': 'tap',
                    'description': 42,
                    'inputSchema': <String, dynamic>{'type': 'object'},
                  },
                ],
              },
            ],
            'capabilities': <String>['screenshot'],
          }),
        );
        final client = VmServiceClient.forTest(fake, 'iso-1');

        final result = await client.handshake();

        expect(fake.lastMethod, equals('ext.leonard.core.handshake'));
        expect(fake.lastIsolateId, equals('iso-1'));
        expect(result.contractVersion, kLeonardProtocolVersion);
        expect(result.extensions, hasLength(1));
        expect(result.extensions.first.namespace, equals('core'));
        expect(result.extensions.first.tools, equals(<String>['tap']));
        expect(result.extensions.first.toolDescriptors, hasLength(1));
        final ToolDescriptor tap =
            result.extensions.first.toolDescriptors.single;
        expect(tap.name, 'core.tap');
        expect(tap.description, 'Tap a semantics node.');
        expect(tap.inputSchema, tapSchema);
        expect(result.capabilities, equals(<String>['screenshot']));
      },
    );

    test('legacy names-only manifest leaves descriptors empty', () async {
      final fake = _FakeVmService(
        (method, iso, args) async => _resp(<String, dynamic>{
          'protocolVersion': kLeonardProtocolVersion,
          'extensions': <Map<String, dynamic>>[
            <String, dynamic>{
              'namespace': 'core',
              'tools': <String>['tap'],
            },
          ],
        }),
      );
      final client = VmServiceClient.forTest(fake, 'iso-1');

      final result = await client.handshake();

      expect(result.extensions.single.tools, <String>['tap']);
      expect(result.extensions.single.toolDescriptors, isEmpty);
    });

    test('capabilities default to empty when a pre-0.1.5 binding omits '
        'the field', () async {
      final fake = _FakeVmService(
        (method, iso, args) async => _resp(<String, dynamic>{
          'protocolVersion': kLeonardProtocolVersion,
          'extensions': <Map<String, dynamic>>[],
        }),
      );
      final client = VmServiceClient.forTest(fake, 'iso-1');

      final result = await client.handshake();

      expect(result.capabilities, isEmpty);
    });

    test('non-string capability entries are dropped', () async {
      final fake = _FakeVmService(
        (method, iso, args) async => _resp(<String, dynamic>{
          'protocolVersion': kLeonardProtocolVersion,
          'extensions': <Map<String, dynamic>>[],
          'capabilities': <dynamic>['screenshot', 42, null],
        }),
      );
      final client = VmServiceClient.forTest(fake, 'iso-1');

      final result = await client.handshake();

      expect(result.capabilities, equals(<String>['screenshot']));
    });

    test(
      'handshake throws BindingNotInitializedError on RPC code -32601',
      () async {
        final fake = _FakeVmService((method, iso, args) async {
          throw RPCError('callServiceExtension', -32601, 'method not found');
        });
        final client = VmServiceClient.forTest(fake, 'iso-1');

        await expectLater(
          client.handshake(),
          throwsA(isA<BindingNotInitializedError>()),
        );
      },
    );

    test('handshake rethrows non-(-32601) RPCError unchanged', () async {
      final fake = _FakeVmService((method, iso, args) async {
        throw RPCError('callServiceExtension', 100, 'feature disabled');
      });
      final client = VmServiceClient.forTest(fake, 'iso-1');

      await expectLater(client.handshake(), throwsA(isA<RPCError>()));
    });
  });

  group('protocol version', () {
    Future<void> start(Map<String, dynamic> handshake) =>
        LeonardSession.forTest(
          VmServiceClient.forTest(
            _FakeVmService((method, iso, args) async => _resp(handshake)),
            'iso-1',
          ),
        ).start('goal', const LeonardConfig());

    test('a session refuses a host of protocol version 2', () async {
      await expectLater(
        start(<String, dynamic>{
          'protocolVersion': '2',
          'extensions': <Map<String, dynamic>>[],
        }),
        throwsA(
          isA<ProtocolVersionError>()
              .having((e) => e.hostVersion, 'hostVersion', '2')
              .having((e) => e.agentVersion, 'agentVersion', '3')
              .having((e) => e.host, 'host', isNull)
              .having(
                (e) => '$e',
                'text',
                allOf(contains('version 2'), contains('version 3')),
              ),
        ),
      );
    });

    test('a session refuses a host that states no protocol version', () async {
      await expectLater(
        start(<String, dynamic>{
          // The member an older host used for its version. It is not read.
          'contractVersion': '3',
          'extensions': <Map<String, dynamic>>[],
        }),
        throwsA(
          isA<ProtocolVersionError>()
              .having((e) => e.hostVersion, 'hostVersion', isNull)
              .having(
                (e) => '$e',
                'text',
                allOf(
                  contains('states no Leonard protocol version'),
                  contains('version 3'),
                ),
              ),
        ),
      );
    });

    test('a version that is no String is another version', () async {
      await expectLater(
        start(<String, dynamic>{'protocolVersion': 3}),
        throwsA(
          isA<ProtocolVersionError>().having(
            (e) => e.hostVersion,
            'hostVersion',
            '3',
          ),
        ),
      );
    });
  });

  group('VmServiceClient.executeAction / callExtension', () {
    test('routes plugin tool calls to ext.leonard.<ns>.<tool>', () async {
      final fake = _FakeVmService(
        (method, iso, args) async => _resp(<String, dynamic>{'ok': true}),
      );
      final client = VmServiceClient.forTest(fake, 'iso-1');

      final act = await client.executeAction(
        'router.go',
        const <String, dynamic>{'route': '/home'},
      );
      expect(fake.lastMethod, equals('ext.leonard.router.go'));
      // Each arg value is JSON-encoded on the wire so the binding's
      // `_tryDecode` round-trips nested values.
      expect(fake.lastArgs?['route'], equals('"/home"'));
      expect(act, equals(<String, dynamic>{'ok': true}));
    });

    test('routes core tool calls to ext.leonard.core.<tool>', () async {
      final fake = _FakeVmService(
        (method, iso, args) async => _resp(<String, dynamic>{'ok': true}),
      );
      final client = VmServiceClient.forTest(fake, 'iso-1');

      await client.executeAction('core.tap', const <String, dynamic>{'id': 42});
      expect(fake.lastMethod, equals('ext.leonard.core.tap'));
      expect(fake.lastArgs?['id'], equals('42'));
    });

    test(
      'JSON-encodes nested values so the binding can _tryDecode them back',
      () async {
        final fake = _FakeVmService(
          (method, iso, args) async => _resp(<String, dynamic>{'ok': true}),
        );
        final client = VmServiceClient.forTest(fake, 'iso-1');

        await client.executeAction('forms.fill', const <String, dynamic>{
          'count': 42,
          'target': 'home',
          'payload': <String, dynamic>{'k': 1},
        });
        expect(fake.lastMethod, equals('ext.leonard.forms.fill'));
        expect(fake.lastArgs?['count'], equals('42'));
        expect(fake.lastArgs?['target'], equals('"home"'));
        expect(fake.lastArgs?['payload'], equals('{"k":1}'));
      },
    );

    test('throws ArgumentError on unqualified name (no dot)', () async {
      final fake = _FakeVmService(
        (method, iso, args) async => _resp(<String, dynamic>{}),
      );
      final client = VmServiceClient.forTest(fake, 'iso-1');

      expect(
        () => client.executeAction('tap', const <String, dynamic>{}),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'name')),
      );
      expect(fake.callCount, equals(0));
    });

    test('throws ArgumentError on leading-dot name', () async {
      final fake = _FakeVmService(
        (method, iso, args) async => _resp(<String, dynamic>{}),
      );
      final client = VmServiceClient.forTest(fake, 'iso-1');

      expect(
        () => client.executeAction('.tool', const <String, dynamic>{}),
        throwsA(isA<ArgumentError>()),
      );
      expect(fake.callCount, equals(0));
    });

    test('throws ArgumentError on trailing-dot name', () async {
      final fake = _FakeVmService(
        (method, iso, args) async => _resp(<String, dynamic>{}),
      );
      final client = VmServiceClient.forTest(fake, 'iso-1');

      expect(
        () => client.executeAction('core.', const <String, dynamic>{}),
        throwsA(isA<ArgumentError>()),
      );
      expect(fake.callCount, equals(0));
    });

    test('callExtension passes the literal extension name through', () async {
      final fake = _FakeVmService(
        (method, iso, args) async => _resp(<String, dynamic>{'echo': method}),
      );
      final client = VmServiceClient.forTest(fake, 'iso-1');

      await client.callExtension(
        'ext.leonard.router.snapshot',
        const <String, dynamic>{},
      );
      expect(fake.lastMethod, equals('ext.leonard.router.snapshot'));
    });

    test('non-handshake extensions do NOT translate code -32601', () async {
      final fake = _FakeVmService((method, iso, args) async {
        throw RPCError('callServiceExtension', -32601, 'method not found');
      });
      final client = VmServiceClient.forTest(fake, 'iso-1');

      await expectLater(
        client.executeAction('router.go', const <String, dynamic>{}),
        throwsA(isA<RPCError>()),
      );
    });
  });
}
