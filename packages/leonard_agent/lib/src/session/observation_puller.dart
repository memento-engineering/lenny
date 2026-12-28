/// Typed observation puller for one host.
///
/// Calls `ext.leonard.core.get_stable_observation` through
/// [VmServiceClient.callExtension] and deserializes the response into a typed
/// [Observation]. It asks for what changed since the observation it holds, so
/// a pull is one VM-service call, or two when the changes of the first reply
/// cannot be used.
///
/// Stays internal to `package:leonard_agent` — only the public
/// [StabilityPolicy] enum is exported. Consumers reach the puller
/// indirectly via [LeonardSession.observeWithDiff].
library;

import 'package:leonard_contract/leonard_contract.dart';

import '../errors.dart';
import '../observation/json_patch.dart';
import '../observation/models.dart';
import '../observation/observation_cut.dart';
import '../vm_service_client.dart';

/// Service-extension method we invoke (PRD §10 step 4).
const String _kExtGetStableObservation =
    '$kLeonardExtensionPrefix.core.get_stable_observation';

/// Wire-name mapping for the request's `policy` parameter. Mirrors
/// `kStabilityPolicyWireNames` on the binding side
/// (`packages/leonard_flutter/.../observation_request.dart`).
enum StabilityPolicy {
  /// Default policy: end when all-idle or at the per-action budget; a
  /// route or semantics change first starts a settle that ends on quiet
  /// frames or its budget (the binding's settle budget for a route change,
  /// the per-action budget for a semantics-only change).
  actionRelative('action-relative'),

  /// Stop after N consecutive idle frames.
  quietFrame('quiet-frame'),

  /// Hybrid: quiet-frame OR a wall-clock budget; tags `budget` on
  /// timeout.
  boundedStability('bounded-stability');

  const StabilityPolicy(this.wireName);

  /// Kebab-case wire identifier sent in the request payload — matches
  /// `kStabilityPolicyWireNames` on the binding side (PRD §9.1).
  final String wireName;
}

/// A document as its host sent it, uncut, and the revision that names it.
typedef _Held = ({String revision, Map<String, dynamic> document});

/// Typed wrapper for `get_stable_observation`.
///
/// Constructed by [LeonardSession], one for each host. It holds the last
/// document of its host and that document's revision. One [pull] is one
/// VM-service round-trip, or two when the changes of the first reply cannot be
/// used.
class ObservationPuller {
  ObservationPuller(this._client);

  final VmServiceClient _client;

  /// The namespaces of this host's handshake, in its order. [pull] shares the
  /// extension budget over them. Empty until the session has the handshake.
  List<String> namespaces = const <String>[];

  /// What the next [pull] starts from, or null when it asks for the whole.
  /// Replaced whole and never changed in place, because a pull that still waits
  /// for its reply may start from it. No observation that was handed on shares
  /// a map or a list with it.
  _Held? _held;

  /// Issues one `get_stable_observation` call and returns the raw response
  /// map as the app sent it: undecoded and whole, with no byte budget applied.
  /// It names no revision, and what the next [pull] starts from stays as it is.
  /// This lets diagnostic capture share an already-pinned session connection
  /// instead of opening a second VM-service client.
  Future<Map<String, dynamic>> pullRaw({
    StabilityPolicy policy = StabilityPolicy.actionRelative,
  }) => _call(policy);

  /// Pulls one stable observation and returns it typed.
  ///
  /// The request names the revision this puller holds, if any, in `since`. The
  /// reply's `value` then holds a `document` map, with or without a `core` in
  /// it, or the `changes` that turn the held document into the new one. Changes
  /// that start from another revision or do not apply are not used: the puller
  /// drops what it holds and asks once more, for the whole document.
  ///
  /// Throws [ObservationEnvelopeError] when the second reply cannot be used
  /// either, and when a reply has neither member. When the first call itself
  /// throws, as for a lost reply, what is held stays as it was, so the next
  /// pull names the same revision. When the second call throws, nothing is
  /// held, so the next pull asks for the whole document.
  ///
  /// The top-level `type` belongs to the transport and is deliberately ignored
  /// because DWDS rewrites it.
  ///
  /// The app never cuts the observation. The agent cuts it here, before it is
  /// typed: `document.core` to [coreBudgetBytes], where null means 32,768
  /// bytes, and every other fragment of the document to its share of the
  /// extension budget over [namespaces]. What is held stays whole, because the
  /// next changes may name a part that the cut drops.
  Future<Observation> pull({
    StabilityPolicy policy = StabilityPolicy.actionRelative,
    int? coreBudgetBytes,
  }) async {
    // Read once: another pull may overlap this one, and changes fit only the
    // document that their own request named.
    final _Held? held = _held;
    Map<String, dynamic> resp = await _call(policy, since: held?.revision);
    Map<String, dynamic>? document = _documentOf(resp, held);
    if (document == null) {
      final Object? value = resp['value'];
      if (value is Map && value.containsKey('changes')) {
        _held = null;
        resp = await _call(policy);
        document = _documentOf(resp, null);
      }
    }
    if (document == null) {
      throw ObservationEnvelopeError(
        isolateId: _client.isolateId,
        topLevelKeys: resp.keys,
      );
    }
    final Map<String, dynamic> value = (resp['value'] as Map)
        .cast<String, dynamic>();
    final Object? revision = value['revision'];
    _held = revision is String
        ? (revision: revision, document: document)
        : null;
    final Map<String, dynamic> cut = cutObservation(
      <String, dynamic>{...value, 'document': document},
      namespaces: namespaces,
      coreBudgetBytes: coreBudgetBytes,
    );
    return Observation.fromWire(<String, dynamic>{
      ...cut,
      // A patch with no operations gives a copy. Without it the typed fragments
      // would share nested maps and lists with the held document, and a caller
      // that edits an observation would edit what the next changes apply to.
      'document': applyJsonPatch(cut['document'], const <Object?>[]),
    });
  }

  /// [since] goes out as the bare string: the host compares it as it comes.
  Future<Map<String, dynamic>> _call(StabilityPolicy policy, {String? since}) =>
      _client.callExtension(_kExtGetStableObservation, <String, dynamic>{
        'policy': policy.wireName,
        'since': ?since,
      });

  /// The whole document that [resp] gives a reader that named [held]: the one
  /// it brings, or a copy of the held one with its changes applied. Null when
  /// it gives none.
  static Map<String, dynamic>? _documentOf(
    Map<String, dynamic> resp,
    _Held? held,
  ) {
    final Object? value = resp['value'];
    if (value is! Map) return null;
    Object? document = value['document'];
    final Object? changes = value['changes'];
    if (document is! Map &&
        changes is List &&
        held != null &&
        value['base'] == held.revision) {
      try {
        document = applyJsonPatch(held.document, changes);
      } on JsonPatchError {
        return null;
      }
    }
    return document is Map ? document.cast<String, dynamic>() : null;
  }
}
