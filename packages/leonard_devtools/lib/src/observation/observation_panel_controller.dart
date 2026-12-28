import 'package:flutter/foundation.dart';
import 'package:leonard_agent/leonard_agent.dart' show applyJsonPatch;

/// Asks the connected app for its observation and returns the reply as it came.
///
/// With [since] it asks for what changed from that revision on, and without it
/// for the whole.
typedef ObservationLoader =
    Future<Map<String, Object?>> Function({String? since});

/// What the observation panel shows.
@immutable
final class ObservationPanelState {
  /// Holds nothing by default.
  const ObservationPanelState({
    this.document,
    this.revision,
    this.error,
    this.isLoading = false,
  });

  /// The last observation that could be read, by namespace. Null before the
  /// first.
  final Map<String, Object?>? document;

  /// The revision of [document]. Null when there is none, or its host named
  /// none.
  final String? revision;

  /// Why the last refresh that ended failed. Null when it did not.
  final String? error;

  /// Whether a refresh runs.
  final bool isLoading;
}

/// Holds the observation the panel shows and brings it up to date.
///
/// A refresh that fails leaves the document and its revision as they were. No
/// refresh starts by itself.
final class ObservationPanelController
    extends ValueNotifier<ObservationPanelState> {
  /// Reads through [loader]. Loads nothing before [refresh].
  ObservationPanelController({required ObservationLoader loader})
    : _loader = loader,
      super(const ObservationPanelState());

  final ObservationLoader _loader;

  // Counts the refreshes, so that one can tell that a newer one began.
  int _generation = 0;

  /// Asks for what changed since the held revision, or for the whole when none
  /// is held.
  ///
  /// When the reply cannot be used, as when its changes start from another
  /// revision or do not apply, it asks once more, for the whole. It makes no
  /// third call. A refresh that a newer one overtook changes nothing.
  Future<void> refresh() async {
    final int generation = ++_generation;
    // Read once: changes fit only the document that their own request named.
    final ObservationPanelState held = value;
    value = ObservationPanelState(
      document: held.document,
      revision: held.revision,
      error: held.error,
      isLoading: true,
    );

    ObservationPanelState next;
    try {
      Map<String, Object?> reply = await _loader(since: held.revision);
      if (generation != _generation) return;
      ObservationPanelState? read = _read(reply, held);
      if (read == null) {
        reply = await _loader();
        if (generation != _generation) return;
        read = _read(reply, const ObservationPanelState());
      }
      next =
          read ??
          _failed(held, 'The host sent an observation that cannot be read.');
    } catch (error) {
      if (generation != _generation) return;
      next = _failed(held, '$error');
    }
    value = next;
  }

  @override
  void dispose() {
    // A refresh that still waits then ends without a word.
    _generation++;
    super.dispose();
  }

  static ObservationPanelState _failed(
    ObservationPanelState held,
    String error,
  ) => ObservationPanelState(
    document: held.document,
    revision: held.revision,
    error: error,
  );

  /// What [reply] gives a reader that named the revision of [held]: the document
  /// it brings, or a copy of the held one with its changes applied. Null when
  /// it cannot be used.
  static ObservationPanelState? _read(
    Map<String, Object?> reply,
    ObservationPanelState held,
  ) {
    final Object? value = reply['value'];
    if (value is! Map) return null;
    Object? document = value['document'];
    final Object? changes = value['changes'];
    if (document is! Map &&
        changes is List &&
        held.revision != null &&
        value['base'] == held.revision) {
      try {
        // Works on a copy, so a patch that throws half way costs nothing.
        document = applyJsonPatch(held.document, changes);
      } catch (_) {
        return null;
      }
    }
    if (document is! Map) return null;
    final Object? revision = value['revision'];
    return ObservationPanelState(
      document: document.cast<String, Object?>(),
      revision: revision is String ? revision : null,
    );
  }
}
