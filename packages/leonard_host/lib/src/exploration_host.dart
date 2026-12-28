import 'dart:convert';
import 'dart:developer' as developer;

import 'package:leonard_contract/leonard_contract.dart';

/// Hosts a set of [LeonardExtension]s over the VM service so an external
/// driver (`leonard_cli` / `leonard_drive`) can perceive and act on a
/// non-Flutter Dart program.
///
/// This is the non-Flutter peer of `leonard_flutter`'s `LeonardBinding`:
/// both register the identical `ext.leonard.*` contract, but a plain
/// Dart program has no widget tree, so the host omits the Flutter-only core
/// fragment (semantics / routes / screenshot). Each registered
/// `PerceptionExtension` contributes its `document.<namespace>` fragment,
/// and the document is the whole observation for a non-Flutter target.
///
/// The host builds each perception once, when its extensions have initialized,
/// and keeps them mounted in one [ObservationTree] for the life of the
/// process: the VM-service extensions that read the tree last as long.
///
/// Registers, via `dart:developer`:
///   * `ext.leonard.core.handshake` — protocol version + tool manifest
///   * `ext.leonard.core.get_stable_observation` —
///     `{type: Observation, value: {revision: r, document: {ns: fragment}}}`,
///     or `value: {revision: r, base: since, changes: [operation]}` for a
///     request whose `since` names a revision the host holds
///   * `ext.leonard.core.dump_tree` — `{tree: text}`, the mounted tree as text
///     for a person to read
///   * `ext.leonard.{ns}.{tool}` — `dispatchToolToEnvelope` per tool
///
/// The hosting program must run with the VM service enabled (e.g.
/// `dart run --enable-vm-service`); the driver connects to the printed
/// `ws://…/ws` URI.
class ExplorationHost {
  /// Builds a host over [extensions]. Tools and observation fragments are
  /// gathered lazily on first use (or in [install]); construct with every
  /// extension up front.
  ExplorationHost({
    required List<LeonardExtension> extensions,
    String protocolVersion = kLeonardProtocolVersion,
    void Function(String message)? logger,
  }) : _protocolVersion = protocolVersion,
       _log = logger ?? _noop,
       _registry = ExtensionRegistry(logger: logger) {
    for (final LeonardExtension e in extensions) {
      _registry.register(e);
    }
  }

  final String _protocolVersion;
  final void Function(String) _log;
  final ExtensionRegistry _registry;
  Future<_Prepared>? _prepared;

  static void _noop(String _) {}

  /// Initialize extensions, finalize the tool set, then register every
  /// `ext.leonard.*` VM-service extension. Call once, after the VM
  /// service is up.
  Future<void> install() async {
    final Map<String, LeonardTool> tools = (await _prepare()).tools;

    developer.registerExtension('$kLeonardExtensionPrefix.core.handshake', (
      _,
      _,
    ) async {
      return developer.ServiceExtensionResponse.result(await handshakeJson());
    });
    developer.registerExtension(
      '$kLeonardExtensionPrefix.core.get_stable_observation',
      (_, params) async => developer.ServiceExtensionResponse.result(
        await observationJson(params),
      ),
    );
    // For a person, so the handshake does not list it.
    developer.registerExtension(
      '$kLeonardExtensionPrefix.core.dump_tree',
      (_, _) async =>
          developer.ServiceExtensionResponse.result(await dumpTreeJson()),
    );
    for (final MapEntry<String, LeonardTool> e in tools.entries) {
      developer.registerExtension('$kLeonardExtensionPrefix.${e.key}', (
        _,
        params,
      ) async {
        return developer.ServiceExtensionResponse.result(
          await dispatchToolToEnvelope(
            e.value,
            decodeServiceExtensionParams(params),
          ),
        );
      });
    }
  }

  /// The `core.handshake` response body (JSON string): protocol version plus
  /// the schema-bearing extension manifest the driver lists with `tools`.
  Future<String> handshakeJson() async {
    await _prepare();
    return jsonEncode(<String, Object?>{
      'protocolVersion': _protocolVersion,
      'bindingType': 'LeonardHost',
      'extensions': <Map<String, Object?>>[
        for (final m in _registry.handshakeManifest)
          <String, Object?>{
            'namespace': m.namespace,
            'tools': m.tools,
            'toolDescriptors': m.toolDescriptors,
          },
      ],
      // A pure-Dart target has no widget tree, so no screenshot — but the
      // field is part of the handshake contract, so report it (empty) for
      // uniformity with the Flutter binding.
      'capabilities': const <String>[],
    });
  }

  /// The `core.get_stable_observation` response body (JSON string),
  /// `{type: Observation, value: {revision: <r>, document: {<ns>: <fragment>}}}`.
  /// The host waits for nothing before it reads, so it sends no `stability`.
  ///
  /// [params] are the raw VM-service parameters. A request may name in `since`
  /// the revision its reader holds. When the host holds it too, the value is
  /// `{revision: <r>, base: <since>, changes: [<operation>]}`, where `changes`
  /// is the JSON Patch from the document of `base` to that of `revision`. When
  /// it does not, the reply is whole. Every other parameter is passed over.
  ///
  /// One [ObservationTree.observe] of the kept tree. A tools-only extension (no
  /// [PerceptionExtension] mixin) contributes no fragment, and neither does one
  /// that shows nothing. One that fails is logged, shown as an `error` in the
  /// place of its fragment, or as an `error-<n>` in the place of the part that
  /// failed, and costs the others nothing.
  Future<String> observationJson([
    Map<String, String> params = const <String, String>{},
  ]) async {
    final ObservationTree tree = (await _prepare()).tree;
    return jsonEncode(<String, Object?>{
      'type': 'Observation',
      'value': tree.observe(since: params['since']).toJson(),
    });
  }

  /// The `core.dump_tree` response body (JSON string), `{tree: <text>}`.
  ///
  /// The text is that of [ObservationTree.dumpTree]: each mounted element with
  /// its type, key and element id, as the last observation left it. It builds
  /// nothing and makes no revision.
  Future<String> dumpTreeJson() async {
    final ObservationTree tree = (await _prepare()).tree;
    return jsonEncode(<String, Object?>{'tree': tree.dumpTree()});
  }

  /// Dispatch a fully-qualified tool (`<namespace>.<tool>`) with raw
  /// VM-service string [params] (each value JSON-encoded, as the driver
  /// sends them); returns the `{ok, value, error}` envelope JSON string.
  /// Throws [ArgumentError] when [fqName] is not a registered tool.
  Future<String> invokeToolJson(
    String fqName,
    Map<String, String> params,
  ) async {
    final Map<String, LeonardTool> tools = (await _prepare()).tools;
    final LeonardTool? tool = tools[fqName];
    if (tool == null) {
      throw ArgumentError.value(fqName, 'fqName', 'unknown tool');
    }
    return dispatchToolToEnvelope(tool, decodeServiceExtensionParams(params));
  }

  /// Run extension `initialize` once, finalize the merged tool set and mount
  /// the tree. Idempotent — safe to call from every public entrypoint, also
  /// when two of them are called at once: both wait for the same start.
  Future<_Prepared> _prepare() => _prepared ??= _start();

  Future<_Prepared> _start() async {
    await _registry.initializeAll();
    final Map<String, LeonardTool> tools = _registry.mergedTools();
    // After initialize, which sets up the state a perception reads.
    final ObservationTree tree = ObservationTree(
      sources: {
        for (final LeonardExtension e in _registry.extensions)
          if (e is PerceptionExtension) e.namespace: e.buildPerception,
      },
      log: _log,
    );
    return (tools: tools, tree: tree);
  }
}

/// What the host has once its extensions have initialized.
typedef _Prepared = ({Map<String, LeonardTool> tools, ObservationTree tree});
