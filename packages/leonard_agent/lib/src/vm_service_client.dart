/// Typed wrapper around `package:vm_service` for the harness's binding
/// service-extension calls.
///
/// This is the only place inside `package:leonard_agent` that depends
/// on `package:vm_service`. Everything else routes through this seam so
/// the observation puller, model provider, validator, trajectory writer,
/// and DevTools transport share one abstraction.
library;

import 'dart:convert';

import 'package:leonard_contract/leonard_contract.dart';
import 'package:meta/meta.dart';
import 'package:vm_service/vm_service.dart';

import 'errors.dart';
import 'provider/types.dart';
import 'types.dart';

/// JSON-RPC standard "method not found" code — what the VM service
/// returns when a service extension is not registered (i.e. the
/// target app's `LeonardBinding` is absent).
const int _kMethodNotFoundRpc = -32601;

/// Typed VM-service client used by [LeonardSession].
///
/// Two construction modes:
///   - [fromVmService] wraps an already-connected [VmService]
///     supplied by the caller (e.g. the DevTools extension's
///     `serviceManager.service`) as a borrowed connection.
///   - [fromOwnedVmService] resolves the first isolate for a connection
///     opened by the I/O-only entrypoint and marks it as owned.
///
/// Platform imports are confined by `tool/check_no_dart_io.sh`. Tests inject a
/// fake via [VmServiceClient.forTest].
class VmServiceClient {
  VmServiceClient._(this._vm, this._isolateId, {bool ownsConnection = false})
    : _ownsConnection = ownsConnection;

  /// Wrap an already-connected [VmService] and pin [isolateId] as the
  /// binding's home isolate.
  ///
  /// Web-safe: pulls in only `package:vm_service/vm_service.dart` — no
  /// `dart:io`. The DevTools extension uses this to reuse the live
  /// `serviceManager.service` connection rather than opening its own.
  /// The caller owns the connection's lifetime, so a client built this
  /// way is BORROWED: [dispose] is a no-op and will NOT tear down a
  /// connection it did not create.
  factory VmServiceClient.fromVmService(VmService vm, String isolateId) {
    return VmServiceClient._(vm, isolateId);
  }

  /// Resolve the first isolate for an already-open, owned [VmService].
  ///
  /// Connection creation lives in the I/O-only entrypoint. This assembly
  /// method preserves the same isolate-resolution path for owned clients while
  /// keeping the web-safe client library free of platform imports.
  @internal
  static Future<VmServiceClient> fromOwnedVmService(VmService vm) async {
    final VM state = await vm.getVM();
    final List<IsolateRef> isolates = state.isolates ?? const <IsolateRef>[];
    if (isolates.isEmpty) {
      throw StateError(
        'VM service connection has no isolates; cannot bind '
        'LeonardBinding to a target isolate.',
      );
    }
    final String? id = isolates.first.id;
    if (id == null) {
      throw StateError('First isolate has no id.');
    }
    return VmServiceClient._(vm, id, ownsConnection: true);
  }

  /// Test-only alias for [fromVmService]. Retained so existing tests
  /// compile unchanged; new code should use [fromVmService]. Pass
  /// `ownsConnection: true` to exercise owning disposal.
  @visibleForTesting
  factory VmServiceClient.forTest(
    VmService vm,
    String isolateId, {
    bool ownsConnection = false,
  }) {
    return VmServiceClient._(vm, isolateId, ownsConnection: ownsConnection);
  }

  final VmService _vm;
  final String _isolateId;

  /// Isolate pinned for every service-extension call.
  String get isolateId => _isolateId;

  /// Whether the I/O entrypoint created [_vm] and therefore owns its lifetime.
  /// Borrowed connections ([fromVmService]) set this false so [dispose] never
  /// tears down a shared connection (e.g. DevTools' `serviceManager.service`).
  final bool _ownsConnection;

  /// Exercise the owning connect path with an already-open [vm].
  ///
  /// Unlike [forTest], this asks [vm] for its VM/isolate list and therefore
  /// covers the same isolate-resolution protocol as the I/O entrypoint.
  @visibleForTesting
  static Future<VmServiceClient> connectForTest(VmService vm) {
    return fromOwnedVmService(vm);
  }

  /// Exchange the `ext.leonard.core.handshake` protocol
  /// version and active extension manifest.
  ///
  /// Throws [BindingNotInitializedError] when the extension is absent
  /// (RPC error code `-32601`, "method not found"), and
  /// [ProtocolVersionError] when the host's `protocolVersion` is absent or is
  /// not [kLeonardProtocolVersion].
  Future<HandshakeResult> handshake() async {
    final Map<String, dynamic> json = await _safeCall(
      '$kLeonardExtensionPrefix.core.handshake',
      const <String, dynamic>{},
    );
    final Object? rawVersion = json['protocolVersion'];
    if (rawVersion != kLeonardProtocolVersion) {
      throw ProtocolVersionError(
        agentVersion: kLeonardProtocolVersion,
        hostVersion: rawVersion?.toString(),
      );
    }
    final Object? rawExtensions = json['extensions'];
    final Object? rawCapabilities = json['capabilities'];
    final List<ExtensionManifestEntry> extensions = <ExtensionManifestEntry>[];
    if (rawExtensions is List) {
      for (final Object? entry in rawExtensions) {
        if (entry is! Map) continue;
        final Object? namespace = entry['namespace'];
        final Object? tools = entry['tools'];
        if (namespace is! String) continue;
        final List<String> toolList = <String>[];
        if (tools is List) {
          for (final Object? tool in tools) {
            if (tool is String) toolList.add(tool);
          }
        }
        final Set<String> advertisedTools = toolList.toSet();
        final Map<String, ToolDescriptor> descriptorsByName =
            <String, ToolDescriptor>{};
        final Object? rawDescriptors = entry['toolDescriptors'];
        if (rawDescriptors is List) {
          for (final Object? descriptor in rawDescriptors) {
            if (descriptor is! Map) continue;
            final Object? name = descriptor['name'];
            final Object? description = descriptor['description'];
            final Object? inputSchema = descriptor['inputSchema'];
            if (name is! String ||
                name.isEmpty ||
                name.contains('.') ||
                !advertisedTools.contains(name) ||
                description is! String ||
                inputSchema is! Map) {
              continue;
            }
            descriptorsByName.putIfAbsent(
              name,
              () => ToolDescriptor(
                name: '$namespace.$name',
                description: description,
                inputSchema: Map<String, dynamic>.from(inputSchema),
              ),
            );
          }
        }
        extensions.add(
          ExtensionManifestEntry(
            namespace: namespace,
            tools: toolList,
            toolDescriptors: <ToolDescriptor>[
              for (final String name in toolList)
                if (descriptorsByName[name] case final ToolDescriptor tool)
                  tool,
            ],
          ),
        );
      }
    }
    // Capabilities are tolerant: older bindings (pre-0.1.5) omit the field
    // entirely, in which case the manifest simply carries no capabilities.
    final List<String> capabilities = <String>[];
    if (rawCapabilities is List) {
      for (final Object? cap in rawCapabilities) {
        if (cap is String) capabilities.add(cap);
      }
    }
    return HandshakeResult(
      contractVersion: kLeonardProtocolVersion,
      extensions: extensions,
      capabilities: capabilities,
    );
  }

  /// Invoke the per-tool VM service extension that the binding registers
  /// via `ExtensionContext.registerExtension`:
  /// `ext.leonard.<namespace>.<tool>`.
  ///
  /// [name] must be the fully-qualified `<namespace>.<tool>` token that
  /// `buildExtensionTools` emits and `LoopHost.executeAction` documents
  /// (e.g. `'core.tap'`, `'router.go'`). Throws [ArgumentError] when
  /// [name] is unqualified or has a leading/trailing dot.
  ///
  /// Each value in [args] is JSON-encoded on the wire so the binding's
  /// `_decodeParams`/`_tryDecode` (`core_extension.dart:156-172`) round-trips
  /// nested maps and lists. Scalars survive either form; encoding
  /// uniformly avoids special-casing.
  Future<Map<String, dynamic>> executeAction(
    String name,
    Map<String, dynamic> args,
  ) {
    final int dot = name.indexOf('.');
    if (dot <= 0 || dot == name.length - 1) {
      throw ArgumentError.value(
        name,
        'name',
        'action name must be qualified as <namespace>.<tool>',
      );
    }
    final String namespace = name.substring(0, dot);
    final String tool = name.substring(dot + 1);
    final String ext = '$kLeonardExtensionPrefix.$namespace.$tool';
    final Map<String, dynamic> encoded = <String, dynamic>{
      for (final MapEntry<String, dynamic> e in args.entries)
        e.key: jsonEncode(e.value),
    };
    return _safeCall(ext, encoded);
  }

  /// Generic escape hatch for extension-provided extensions (used to
  /// pull extension contributions). The [extension] string is passed
  /// through verbatim.
  Future<Map<String, dynamic>> callExtension(
    String extension,
    Map<String, dynamic> args,
  ) => _safeCall(extension, args);

  /// Dispose the VM-service connection — but ONLY if the I/O entrypoint
  /// created it. A client built from a BORROWED connection
  /// ([fromVmService], e.g. DevTools' shared `serviceManager.service`)
  /// must not tear down a connection it does not own, so dispose is a
  /// no-op there. This is what stops a DevTools session teardown from
  /// killing the panel's live link to the app.
  Future<void> dispose() =>
      _ownsConnection ? _vm.dispose() : Future<void>.value();

  Future<Map<String, dynamic>> _safeCall(
    String ext,
    Map<String, dynamic> args,
  ) async {
    try {
      final Response r = await _vm.callServiceExtension(
        ext,
        isolateId: _isolateId,
        args: args,
      );
      return r.json ?? const <String, dynamic>{};
    } on RPCError catch (e) {
      if (ext == '$kLeonardExtensionPrefix.core.handshake' &&
          e.code == _kMethodNotFoundRpc) {
        throw BindingNotInitializedError();
      }
      rethrow;
    }
  }
}
