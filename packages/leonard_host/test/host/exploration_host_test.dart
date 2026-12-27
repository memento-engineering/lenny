import 'dart:convert';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:leonard_agent/leonard_agent.dart' show Observation;
import 'package:leonard_contract/leonard_contract.dart';
import 'package:leonard_host/leonard_host.dart';
import 'package:test/test.dart';

void main() {
  group('ExplorationHost wire shapes', () {
    test('handshake advertises protocol version + tool manifest', () async {
      final host = ExplorationHost(
        extensions: <LeonardExtension>[_DemoExtension()],
      );
      final hs = jsonDecode(await host.handshakeJson()) as Map<String, dynamic>;
      expect(hs['protocolVersion'], '2');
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
        final Observation obs = Observation.fromJson(value);
        expect(obs.extensions.keys, contains('demo'));
        // The projected field survives serialization.
        expect(jsonEncode(value['extensions']), contains('count'));
      },
    );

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
        final value =
            (jsonDecode(await host.observationJson()) as Map)['value'] as Map;
        expect(value['extensions'], isEmpty);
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
          _UndecodableExtension(),
          _DemoExtension(),
        ],
      );
      final value =
          (jsonDecode(await host.observationJson()) as Map)['value'] as Map;
      final extensions = value['extensions'] as Map;
      expect(extensions['demo'], <String, Object?>{'count': 0});
      expect(extensions.containsKey('undecodable'), isFalse);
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
}

/// A perception+tools extension: `bump` mutates a counter that the
/// observation fragment projects.
class _DemoExtension extends LeonardExtension with PerceptionExtension {
  int _count = 0;

  @override
  String get namespace => 'demo';

  @override
  List<LeonardTool> get tools => <LeonardTool>[_BumpTool(this)];

  @override
  Future<void> initialize(ExtensionContext ctx) async {}

  @override
  Future<BusyState> busyState() async => BusyState.idle;

  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}

  @override
  Future<void> dispose() async {}

  @override
  Component buildPerception() => _DemoPerception(_count);
}

class _DemoPerception extends StatelessComponent {
  const _DemoPerception(this.count);

  final int count;

  @override
  Component build(BuildContext ctx) =>
      Node('demo', children: <Component>[Field('count', count)]);
}

/// A perception extension whose fragment holds a value JSON cannot hold.
class _UndecodableExtension extends LeonardExtension with PerceptionExtension {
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
  Component buildPerception() => Node(
    'undecodable',
    children: <Component>[JsonData('at', DateTime(2020))],
  );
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
