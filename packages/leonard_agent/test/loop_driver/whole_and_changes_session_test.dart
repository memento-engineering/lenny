/// One scripted session, run against a host that answers every request whole
/// and against one that answers with changes. What the model reads and what is
/// recorded must not tell the two apart.
library;

import 'dart:convert';

import 'package:leonard_agent/leonard_agent.dart';
import 'package:leonard_contract/leonard_contract.dart'
    show kLeonardProtocolVersion;
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';

/// What the hosts show in one turn. [changes] lead from the turn before.
typedef _Turn = ({
  String revision,
  int durationMs,
  String document,
  String? changes,
});

/// The documents and the patches are written by hand, so that neither is
/// computed from the other. A member that a patch adds in a map stands last in
/// the document too: the order of members is not what this test pins.
const List<_Turn> _script = <_Turn>[
  (
    revision: 's-1',
    durationMs: 11,
    document: '''
{"core": {
   "semantics": [
     {"id": 1, "role": "button", "label": "Save", "actions": ["tap"], "rect": [0, 0, 10, 10]},
     {"id": 2, "role": "text", "label": "Draft", "rect": [0, 10, 10, 20]}],
   "route_layers": [{"node": 1, "name": "Home"}],
   "errors": []},
 "router": {"path": "/home", "history": [{"path": "/"}]}}''',
    changes: null,
  ),
  // A label is replaced and a record is added.
  (
    revision: 's-2',
    durationMs: 22,
    document: '''
{"core": {
   "semantics": [
     {"id": 1, "role": "button", "label": "Save", "actions": ["tap"], "rect": [0, 0, 10, 10]},
     {"id": 2, "role": "text", "label": "Saved", "rect": [0, 10, 10, 20]},
     {"id": 3, "role": "text", "label": "Undo", "rect": [0, 20, 10, 30]}],
   "route_layers": [{"node": 1, "name": "Home"}],
   "errors": []},
 "router": {"path": "/home", "history": [{"path": "/"}]}}''',
    changes: '''
[{"op": "replace", "path": "/core/semantics/1/label", "value": "Saved"},
 {"op": "add", "path": "/core/semantics/2",
  "value": {"id": 3, "role": "text", "label": "Undo", "rect": [0, 20, 10, 30]}}]''',
  ),
  // Nothing changes.
  (
    revision: 's-2',
    durationMs: 33,
    document: '''
{"core": {
   "semantics": [
     {"id": 1, "role": "button", "label": "Save", "actions": ["tap"], "rect": [0, 0, 10, 10]},
     {"id": 2, "role": "text", "label": "Saved", "rect": [0, 10, 10, 20]},
     {"id": 3, "role": "text", "label": "Undo", "rect": [0, 20, 10, 30]}],
   "route_layers": [{"node": 1, "name": "Home"}],
   "errors": []},
 "router": {"path": "/home", "history": [{"path": "/"}]}}''',
    changes: '[]',
  ),
  // A record is removed, the route changes and `dio` appears.
  (
    revision: 's-3',
    durationMs: 44,
    document: '''
{"core": {
   "semantics": [
     {"id": 1, "role": "button", "label": "Save", "actions": ["tap"], "rect": [0, 0, 10, 10]},
     {"id": 3, "role": "text", "label": "Undo", "rect": [0, 20, 10, 30]}],
   "route_layers": [{"node": 1, "name": "Home"}],
   "errors": []},
 "router": {"path": "/saved", "history": [{"path": "/"}]},
 "dio": {"requests": [{"url": "/save", "status": 200}]}}''',
    changes: '''
[{"op": "remove", "path": "/core/semantics/1"},
 {"op": "replace", "path": "/router/path", "value": "/saved"},
 {"op": "add", "path": "/dio",
  "value": {"requests": [{"url": "/save", "status": 200}]}}]''',
  ),
  // A record moves and `dio` goes.
  (
    revision: 's-4',
    durationMs: 55,
    document: '''
{"core": {
   "semantics": [
     {"id": 3, "role": "text", "label": "Undo", "rect": [0, 20, 10, 30]},
     {"id": 1, "role": "button", "label": "Save", "actions": ["tap"], "rect": [0, 0, 10, 10]}],
   "route_layers": [{"node": 1, "name": "Home"}],
   "errors": []},
 "router": {"path": "/saved", "history": [{"path": "/"}]}}''',
    changes: '''
[{"op": "move", "from": "/core/semantics/1", "path": "/core/semantics/0"},
 {"op": "remove", "path": "/dio"}]''',
  ),
];

/// Shows one turn of [_script] for each request. With [sendsChanges] it
/// answers a request that names the revision of the turn before with changes.
class _ScriptedHost extends VmService {
  _ScriptedHost({required this.sendsChanges})
    : super(const Stream<dynamic>.empty(), (_) {});

  final bool sendsChanges;

  /// The `since` of each request, null for one that names none.
  final List<Object?> sinces = <Object?>[];

  /// The `value` of each reply.
  final List<Map<String, dynamic>> replies = <Map<String, dynamic>>[];

  @override
  Future<Response> callServiceExtension(
    String method, {
    String? isolateId,
    Map<String, dynamic>? args,
  }) async => Response()
    ..json = switch (method) {
      'ext.leonard.core.handshake' => <String, dynamic>{
        'protocolVersion': kLeonardProtocolVersion,
        'extensions': <Object>[
          for (final String namespace in <String>['core', 'router', 'dio'])
            <String, dynamic>{'namespace': namespace, 'tools': <String>[]},
        ],
      },
      'ext.leonard.core.get_stable_observation' => <String, dynamic>{
        'type': 'Observation',
        'value': _observe(args?['since']),
      },
      _ => <String, dynamic>{'ok': true},
    };

  Map<String, dynamic> _observe(Object? since) {
    final int index = replies.length;
    final _Turn turn = _script[index];
    final bool patches =
        sendsChanges && index > 0 && since == _script[index - 1].revision;
    final Map<String, dynamic> value = <String, dynamic>{
      'revision': turn.revision,
      if (patches) ...<String, dynamic>{
        'base': since,
        'changes': jsonDecode(turn.changes!),
      } else
        'document': jsonDecode(turn.document),
      'stability': <String, dynamic>{
        'policy': 'action-relative',
        'terminated_by': 'idle',
        'duration_ms': turn.durationMs,
        'settled': true,
        'framework_busy': <String, dynamic>{'anyBusy': false},
        'extensions_busy': <Object>[],
      },
    };
    sinces.add(since);
    replies.add(value);
    return value;
  }

  @override
  Future<void> dispose() async {}
}

/// Waits four times and is then done, and records each prompt.
class _RecordingProvider extends ModelProvider {
  final List<String> prompts = <String>[];

  @override
  ModelCapabilities get capabilities => const ModelCapabilities(
    vision: false,
    preserveThinking: false,
    maxContext: 8000,
    supportsToolUse: true,
  );

  @override
  Stream<ThinkingDelta> thinking() => const Stream<ThinkingDelta>.empty();

  @override
  Future<ModelDecision> decide(
    ConversationSnapshot snapshot,
    ActionSchema schema,
  ) async {
    prompts.add(jsonEncode(snapshot.toJson()));
    return ModelDecision(
      action: prompts.length < _script.length
          ? (tool: 'core.wait', args: const <String, dynamic>{})
          : (
              tool: 'core.done',
              args: const <String, dynamic>{'reason': 'saved'},
            ),
    );
  }
}

class _MemorySink extends TrajectorySink {
  final List<String> lines = <String>[];

  @override
  Future<void> writeLine(String line) async => lines.add(line);

  @override
  Future<void> flush() async {}

  @override
  Future<void> close() async {}
}

ToolDescriptor _tool(String name, Map<String, dynamic> properties) =>
    ToolDescriptor(
      name: name,
      description: name,
      inputSchema: <String, dynamic>{
        'type': 'object',
        'properties': properties,
        'additionalProperties': false,
      },
    );

Future<
  ({List<String> prompts, List<String> trajectory, SessionOutcome outcome})
>
_run(_ScriptedHost vm) async {
  final LeonardSession session = LeonardSession.forTest(
    VmServiceClient.forTest(vm, 'iso-1'),
  );
  await session.start('save the draft', const LeonardConfig());
  final DefaultLoopHost host = DefaultLoopHost.fromSession(
    session: session,
    coreTools: <ToolDescriptor>[
      _tool('core.wait', <String, dynamic>{}),
      _tool('core.done', <String, dynamic>{
        'reason': <String, dynamic>{'type': 'string'},
      }),
    ],
    extensionTools: const <String, List<ToolDescriptor>>{},
    goal: 'save the draft',
    agentsMd: 'AGENTS',
  );
  final _MemorySink sink = _MemorySink();
  final TrajectoryWriter writer = TrajectoryWriter(sink);
  await writer.writeHeader(
    const SessionHeader(
      goal: 'save the draft',
      agentsMdHash: 'hash',
      buildIdentifier: 'build',
      modelIdentifier: 'fake',
      harnessVersion: '0',
      extensions: <ExtensionManifestRecord>[],
      config: <String, dynamic>{},
    ),
  );
  final _RecordingProvider provider = _RecordingProvider();
  final DateTime now = DateTime.utc(2026);
  final SessionTermination termination = await LoopDriver(
    host: host,
    provider: provider,
    conversation: ConversationBuilder(
      systemMessage: '${host.agentsMd}\n\n${host.goal}',
      tools: host.mergedTools(),
    ),
    validator: const ActionValidator(),
    writer: writer,
    // Fixed, so that no latency differs between two runs.
    clock: () => now,
  ).runSession();
  await session.end();
  return (
    prompts: provider.prompts,
    trajectory: sink.lines,
    outcome: termination.outcome,
  );
}

void main() {
  test('a session reads the same from a host that sends changes', () async {
    final _ScriptedHost wholeHost = _ScriptedHost(sendsChanges: false);
    final _ScriptedHost changesHost = _ScriptedHost(sendsChanges: true);

    final whole = await _run(wholeHost);
    final changes = await _run(changesHost);

    expect(whole.outcome, SessionOutcome.done);
    expect(changes.outcome, SessionOutcome.done);

    expect(whole.prompts, hasLength(5));
    expect(changes.prompts, hasLength(5));
    for (int i = 0; i < 5; i++) {
      expect(changes.prompts[i], whole.prompts[i], reason: 'prompt ${i + 1}');
    }

    // The prompts do hold the screens.
    expect(changes.prompts[1], contains('Undo'));
    expect(changes.prompts[3], contains('/saved'));

    // A header, five turns and a footer.
    expect(whole.trajectory, hasLength(7));
    expect(changes.trajectory, hasLength(7));
    for (int i = 0; i < 7; i++) {
      expect(
        changes.trajectory[i],
        whole.trajectory[i],
        reason: 'trajectory line ${i + 1}',
      );
    }

    // The second run did read changes, so this cannot pass on whole replies.
    expect(changesHost.sinces, <Object?>[null, 's-1', 's-2', 's-2', 's-3']);
    expect(changesHost.replies.first, contains('document'));
    for (final Map<String, dynamic> reply in changesHost.replies.skip(1)) {
      expect(reply, contains('changes'));
      expect(reply, isNot(contains('document')));
    }
    for (final Map<String, dynamic> reply in wholeHost.replies) {
      expect(reply, contains('document'));
    }
  });
}
