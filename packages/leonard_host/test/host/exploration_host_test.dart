import 'dart:convert';
import 'dart:developer' as developer;

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:leonard_agent/leonard_agent.dart' show Observation;
import 'package:leonard_contract/leonard_contract.dart';
import 'package:leonard_host/leonard_host.dart';
import 'package:test/test.dart';

void main() {
  group('ExplorationHost wire shapes', () {
    test('the handshake states protocol version 3', () async {
      final host = ExplorationHost(
        extensions: <LeonardExtension>[_DemoExtension()],
      );
      final hs = jsonDecode(await host.handshakeJson()) as Map<String, dynamic>;
      expect(hs['protocolVersion'], '3');
    });

    test('handshake advertises protocol version + tool manifest', () async {
      final host = ExplorationHost(
        extensions: <LeonardExtension>[_DemoExtension()],
      );
      final hs = jsonDecode(await host.handshakeJson()) as Map<String, dynamic>;
      expect(hs['protocolVersion'], '3');
      final exts = (hs['extensions'] as List).cast<Map<String, dynamic>>();
      expect(exts, hasLength(1));
      expect(exts.single['namespace'], 'demo');
      expect(exts.single['tools'], <String>['bump']);
      expect(exts.single['toolDescriptors'], <Map<String, Object?>>[
        <String, Object?>{
          'name': 'bump',
          'description': 'Increment the demo counter.',
          'inputSchema': <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'by': <String, Object?>{'type': 'integer'},
            },
          },
        },
      ]);
      // A pure-Dart target has no screenshot, but the field is part of the
      // handshake contract (parity with the Flutter binding), so it must be
      // present and empty rather than absent.
      expect(hs['capabilities'], isEmpty);
    });

    test('handshake carries a strict core.tap schema', () async {
      final host = ExplorationHost(
        extensions: <LeonardExtension>[_FakeCoreExtension()],
      );

      final hs = jsonDecode(await host.handshakeJson()) as Map<String, dynamic>;
      final core = ((hs['extensions'] as List<dynamic>).single as Map)
          .cast<String, dynamic>();
      final tap = ((core['toolDescriptors'] as List<dynamic>).single as Map)
          .cast<String, dynamic>();

      expect(core['namespace'], 'core');
      expect(core['tools'], <String>['tap']);
      expect(tap, <String, Object?>{
        'name': 'tap',
        'description': 'Tap a semantics node.',
        'inputSchema': <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'node_id': <String, Object?>{'type': 'integer'},
          },
          'required': <String>['node_id'],
          'additionalProperties': false,
        },
      });
    });

    test(
      'observation is a valid Observation bundle carrying the fragment',
      () async {
        final host = ExplorationHost(
          extensions: <LeonardExtension>[_DemoExtension()],
        );
        final env =
            jsonDecode(await host.observationJson()) as Map<String, dynamic>;
        expect(env['type'], 'Observation');
        final value = (env['value'] as Map).cast<String, dynamic>();
        // The real consumer (leonard_agent) accepts the bundle.
        final Observation obs = Observation.fromWire(value);
        expect(obs.extensions.keys, contains('demo'));
        // The projected field survives serialization.
        expect(jsonEncode(value['document']), contains('count'));
      },
    );

    test('a reply holds its revision and one document', () async {
      final Matcher first = matches(RegExp(r'^[a-z0-9]+-1$'));
      final perceiving = ExplorationHost(
        extensions: <LeonardExtension>[_DemoExtension()],
      );
      final Map<String, Object?> reply = await _reply(perceiving);
      expect(reply.keys, <String>['revision', 'document']);
      expect(reply, <String, Object?>{
        'revision': first,
        'document': <String, Object?>{
          'demo': <String, Object?>{'count': 0},
        },
      });

      final toolsOnly = ExplorationHost(
        extensions: <LeonardExtension>[_ToolsOnlyExtension()],
      );
      expect(await _reply(toolsOnly), <String, Object?>{
        'revision': first,
        'document': <String, Object?>{},
      });
    });

    test(
      'invoke dispatches to the tool and returns the {ok,value} envelope',
      () async {
        final host = ExplorationHost(
          extensions: <LeonardExtension>[_DemoExtension()],
        );
        // The driver JSON-encodes each arg value on the wire: by:2 -> "2".
        final env =
            jsonDecode(
                  await host.invokeToolJson('demo.bump', <String, String>{
                    'by': '2',
                  }),
                )
                as Map<String, dynamic>;
        expect(env['ok'], true);
        expect((env['value'] as Map)['count'], 2);
      },
    );

    test(
      'a tools-only extension contributes no observation fragment',
      () async {
        final host = ExplorationHost(
          extensions: <LeonardExtension>[_ToolsOnlyExtension()],
        );
        expect(await _document(host), isEmpty);
        final hs =
            jsonDecode(await host.handshakeJson()) as Map<String, dynamic>;
        expect(((hs['extensions'] as List).single as Map)['tools'], <String>[
          'noop',
        ]);
      },
    );

    test('a fragment JSON cannot hold costs only its own extension', () async {
      final host = ExplorationHost(
        extensions: <LeonardExtension>[
          _UndecodableExtension(JsonData('at', DateTime(2020))),
          _DemoExtension(),
        ],
      );
      expect(await _document(host), <String, Object?>{
        'undecodable': <String, Object?>{
          'error-1': <String, Object?>{
            'message': startsWith('Invalid argument'),
            'context': startsWith('building JsonData#'),
          },
        },
        'demo': <String, Object?>{'count': 0},
      });
    });

    test('a NaN in one fragment costs only its own extension', () async {
      final List<String> log = <String>[];
      final host = ExplorationHost(
        extensions: <LeonardExtension>[
          _UndecodableExtension(const Field('ratio', double.nan)),
          _DemoExtension(),
        ],
        logger: log.add,
      );

      expect(await _document(host), <String, Object?>{
        'undecodable': <String, Object?>{
          'error': <String, Object?>{
            'message': contains('NaN'),
            'context': 'writing the fragment of undecodable',
          },
        },
        'demo': <String, Object?>{'count': 0},
      });
      expect(log.single, startsWith('perception of undecodable failed: '));
    });

    test('a failed extension is sent as an error in its place', () async {
      final host = ExplorationHost(
        extensions: <LeonardExtension>[_ThrowingExtension(), _DemoExtension()],
      );

      for (int i = 0; i < 2; i++) {
        final Map<String, Object?> document = await _document(host);
        expect(document, <String, Object?>{
          'throwing': <String, Object?>{
            'error': <String, Object?>{
              'message': 'Bad state: no perception',
              'context': 'building the perception of throwing',
            },
          },
          'demo': <String, Object?>{'count': 0},
        });
        expect(document.keys, <String>['throwing', 'demo']);
      }
    });

    test('ten observations build each perception once', () async {
      final demo = _DemoExtension();
      final host = ExplorationHost(extensions: <LeonardExtension>[demo]);

      for (int i = 0; i < 10; i++) {
        expect((await _document(host)).keys, <String>['demo']);
      }

      expect(demo.buildPerceptionCalls, 1);
      expect(demo.initializeCalls, 1);
    });

    test('a kept tree shows the state of the moment', () async {
      final host = ExplorationHost(
        extensions: <LeonardExtension>[_DemoExtension()],
      );
      expect((await _document(host))['demo'], <String, Object?>{'count': 0});

      await host.invokeToolJson('demo.bump', <String, String>{'by': '3'});

      expect((await _document(host))['demo'], <String, Object?>{'count': 3});
    });

    test('two first calls at once mount one tree', () async {
      final demo = _DemoExtension();
      final host = ExplorationHost(extensions: <LeonardExtension>[demo]);

      final Future<String> handshake = host.handshakeJson();
      final Future<String> observation = host.observationJson();
      await Future.wait(<Future<String>>[handshake, observation]);

      expect(demo.initializeCalls, 1);
      expect(demo.buildPerceptionCalls, 1);
    });

    test('invoking an unknown tool throws ArgumentError', () async {
      final host = ExplorationHost(
        extensions: <LeonardExtension>[_DemoExtension()],
      );
      expect(
        () => host.invokeToolJson('demo.nope', const <String, String>{}),
        throwsArgumentError,
      );
    });
  });

  group('a request that names a revision', () {
    ExplorationHost demoHost() =>
        ExplorationHost(extensions: <LeonardExtension>[_DemoExtension()]);

    test('gets the changes since it', () async {
      final ExplorationHost host = demoHost();
      final Object? held = (await _reply(host))['revision'];
      await host.invokeToolJson('demo.bump', <String, String>{'by': '3'});

      final Map<String, Object?> reply = await _reply(
        host,
        // Any other parameter is passed over.
        <String, String>{'policy': 'nobody', 'since': '$held'},
      );

      expect(reply.keys, <String>['revision', 'base', 'changes']);
      expect(reply['base'], held);
      expect(reply['changes'], <Object?>[
        <String, Object?>{'op': 'replace', 'path': '/demo/count', 'value': 3},
      ]);
      final Map<String, Object?> whole = await _reply(host);
      expect(whole['revision'], reply['revision']);
      expect(whole['revision'], isNot(held));
    });

    test('gets no changes when nothing changed', () async {
      final ExplorationHost host = demoHost();
      final Object? held = (await _reply(host))['revision'];

      expect(
        await _reply(host, <String, String>{'since': '$held'}),
        <String, Object?>{
          'revision': held,
          'base': held,
          'changes': <Object?>[],
        },
      );
    });

    test('gets a whole reply when it is unknown', () async {
      final ExplorationHost host = demoHost();
      final Object? newest = (await _reply(host))['revision'];
      final Object? other = (await _reply(demoHost()))['revision'];

      for (final String since in <String>['nobody-1', '$other']) {
        expect(
          await _reply(host, <String, String>{'since': since}),
          <String, Object?>{
            'revision': newest,
            'document': <String, Object?>{
              'demo': <String, Object?>{'count': 0},
            },
          },
        );
      }
    });
  });

  group('dump_tree', () {
    test('dump_tree holds a document for each perception extension', () async {
      final host = ExplorationHost(
        extensions: <LeonardExtension>[
          _DemoExtension(),
          _ToolsOnlyExtension(),
          _ThrowingExtension(),
          _UndecodableExtension(JsonData('at', DateTime(2020))),
        ],
      );

      final Map<String, Object?> reply =
          (jsonDecode(await host.dumpTreeJson()) as Map).cast();

      expect(reply.keys, <String>['tree']);
      final List<String> lines = const LineSplitter().convert(
        reply['tree']! as String,
      );
      final RegExp key = RegExp(
        r'key: \[ValueKey<\(String, int\)> <\((.+), \d+\)>\]',
      );
      // The one that threw mounted nothing, and tools mount nothing either.
      expect(
        <String>[
          for (final String line in lines)
            if (key.firstMatch(line) case final RegExpMatch match) match[1]!,
        ],
        <String>['demo', 'undecodable'],
      );
      expect(
        lines.where(
          (String line) => line.contains('componentType: Document (info)'),
        ),
        hasLength(2),
      );
    });

    test('dump_tree leaves the revision as it is', () async {
      final host = ExplorationHost(
        extensions: <LeonardExtension>[_DemoExtension()],
      );
      final Map<String, Object?> before = await _reply(host);

      await host.dumpTreeJson();

      expect(await _reply(host), before);
    });

    // The one install() of this file: a name is registered once in a process.
    test('dump_tree is registered by install and the removed diagnostics call '
        'is not', () async {
      await ExplorationHost(
        extensions: <LeonardExtension>[_DemoExtension()],
      ).install();

      // The name is taken, so the host has it.
      expect(
        () => _register('ext.leonard.core.dump_tree'),
        throwsArgumentError,
      );
      // In two parts, so that this file does not hold the name itself. It is
      // free, so the host did not take it.
      final String removed = <String>['get_diagnostics', '_tree'].join();
      expect(() => _register('ext.leonard.core.$removed'), returnsNormally);
    });
  });
}

/// Registers [name] with the VM service. Throws an [ArgumentError] when it is
/// registered already.
void _register(String name) => developer.registerExtension(
  name,
  (_, _) async => developer.ServiceExtensionResponse.result('{}'),
);

/// The `value` of one reply of [host] to a request with [params].
Future<Map<String, Object?>> _reply(
  ExplorationHost host, [
  Map<String, String> params = const <String, String>{},
]) async =>
    ((jsonDecode(await host.observationJson(params)) as Map)['value'] as Map)
        .cast<String, Object?>();

/// The `document` of one reply of [host].
Future<Map<String, Object?>> _document(ExplorationHost host) async =>
    ((await _reply(host))['document'] as Map).cast<String, Object?>();

/// A perception+tools extension: `bump` mutates a counter that the
/// observation fragment projects.
class _DemoExtension extends LeonardExtension with PerceptionExtension {
  int _count = 0;
  int initializeCalls = 0;
  int buildPerceptionCalls = 0;

  @override
  String get namespace => 'demo';

  @override
  List<LeonardTool> get tools => <LeonardTool>[_BumpTool(this)];

  @override
  Future<void> initialize(ExtensionContext ctx) async {
    initializeCalls++;
  }

  @override
  Future<BusyState> busyState() async => BusyState.idle;

  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}

  @override
  Future<void> dispose() async {}

  @override
  Component buildPerception() {
    buildPerceptionCalls++;
    return _DemoPerception(this);
  }
}

class _DemoPerception extends StatelessComponent {
  const _DemoPerception(this.extension);

  final _DemoExtension extension;

  @override
  Component build(BuildContext ctx) {
    ctx.watch<ObservationTime>();
    return Node(
      'demo',
      children: <Component>[Field('count', extension._count)],
    );
  }
}

/// A perception extension whose fragment holds a value JSON cannot hold.
class _UndecodableExtension extends LeonardExtension with PerceptionExtension {
  _UndecodableExtension(this.child);

  final Component child;

  @override
  String get namespace => 'undecodable';

  @override
  List<LeonardTool> get tools => const <LeonardTool>[];

  @override
  Future<void> initialize(ExtensionContext ctx) async {}

  @override
  Future<BusyState> busyState() async => BusyState.idle;

  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}

  @override
  Future<void> dispose() async {}

  @override
  Component buildPerception() =>
      Node('undecodable', children: <Component>[child]);
}

/// A perception extension that gives no component.
class _ThrowingExtension extends LeonardExtension with PerceptionExtension {
  @override
  String get namespace => 'throwing';

  @override
  List<LeonardTool> get tools => const <LeonardTool>[];

  @override
  Future<void> initialize(ExtensionContext ctx) async {}

  @override
  Future<BusyState> busyState() async => BusyState.idle;

  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}

  @override
  Future<void> dispose() async {}

  @override
  Component buildPerception() => throw StateError('no perception');
}

class _BumpTool extends LeonardTool {
  _BumpTool(this.owner);

  final _DemoExtension owner;

  @override
  String get name => 'bump';

  @override
  String get description => 'Increment the demo counter.';

  @override
  JsonSchema get inputSchema => const JsonSchema(<String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'by': <String, Object?>{'type': 'integer'},
    },
  });

  @override
  Future<ToolResult> call(Map<String, Object?> args) async {
    owner._count += (args['by'] as int?) ?? 1;
    return ToolResult(
      ok: true,
      value: <String, Object?>{'count': owner._count},
    );
  }
}

class _ToolsOnlyExtension extends LeonardExtension {
  @override
  String get namespace => 'toolsonly';

  @override
  List<LeonardTool> get tools => <LeonardTool>[_NoopTool()];

  @override
  Future<void> initialize(ExtensionContext ctx) async {}

  @override
  Future<BusyState> busyState() async => BusyState.idle;

  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}

  @override
  Future<void> dispose() async {}
}

class _NoopTool extends LeonardTool {
  @override
  String get name => 'noop';

  @override
  String get description => 'Does nothing.';

  @override
  JsonSchema get inputSchema =>
      const JsonSchema(<String, Object?>{'type': 'object'});

  @override
  Future<ToolResult> call(Map<String, Object?> args) async =>
      const ToolResult(ok: true, value: <String, Object?>{});
}

class _FakeCoreExtension extends LeonardExtension {
  @override
  String get namespace => 'core';

  @override
  List<LeonardTool> get tools => const <LeonardTool>[_StrictTapTool()];

  @override
  Future<void> initialize(ExtensionContext ctx) async {}

  @override
  Future<BusyState> busyState() async => BusyState.idle;

  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}

  @override
  Future<void> dispose() async {}
}

class _StrictTapTool extends LeonardTool {
  const _StrictTapTool();

  @override
  String get name => 'tap';

  @override
  String get description => 'Tap a semantics node.';

  @override
  JsonSchema get inputSchema => const JsonSchema(<String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'node_id': <String, Object?>{'type': 'integer'},
    },
    'required': <String>['node_id'],
    'additionalProperties': false,
  });

  @override
  Future<ToolResult> call(Map<String, Object?> args) async =>
      const ToolResult(ok: true);
}
