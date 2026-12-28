library;

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';

import '../contract/observation_tree.dart';
import '../errors/error_ring_buffer.dart';
import '../semantics/semantics_capture.dart';

/// Holds the semantics capture the core perception shows.
///
/// Flutter's semantics tree has to be read, and that read is asynchronous. So
/// the binding captures it for each observation and hands it in here, and the
/// build stays synchronous.
final class CoreSemantics extends StateNotifier<SemanticsSnapshot> {
  /// Starts with the snapshot of an app that shows nothing.
  CoreSemantics() : super(SemanticsSnapshot.empty);

  /// Has the core perception show [snapshot] from the next read on.
  void show(SemanticsSnapshot snapshot) => state = snapshot;
}

/// The perception of the host itself (PRD §9.2): `semantics`, `route_layers`
/// and `errors`, in that order.
///
/// The binding mounts it under the namespace `core` and sends its fragment as
/// `document.core`, like that of every other namespace. What describes one
/// reply and not the app, the stability and the screenshot, is not in it: the
/// binding puts both beside the document.
class CorePerception extends StatelessComponent {
  /// Shows the capture that [semantics] holds, and what [readErrors] gives at
  /// each observation.
  const CorePerception(this.semantics, this.readErrors, {super.key});

  /// Holds the last capture. Its owner disposes it.
  final CoreSemantics semantics;

  /// Reads the entries of the errors the host has recorded.
  final List<ErrorEntry> Function() readErrors;

  @override
  Component build(BuildContext context) =>
      StateNotifierProvider<CoreSemantics, SemanticsSnapshot>.value(
        value: semantics,
        child: _CoreFragment(readErrors),
      );
}

class _CoreFragment extends StatelessComponent {
  const _CoreFragment(this.readErrors);

  final List<ErrorEntry> Function() readErrors;

  @override
  Component build(BuildContext context) {
    // For the errors, which nothing announces.
    context.watch<ObservationTime>();
    final SemanticsSnapshot snapshot = context.watch<SemanticsSnapshot>();
    return Node(
      'core',
      children: <Component>[
        Sequence(
          'semantics',
          children: <Component>[
            Each<_SemanticsRecord>(
              <_SemanticsRecord>[
                for (final Map<String, Object> members in snapshot.nodes)
                  _SemanticsRecord(members),
              ],
              keyOf: (_SemanticsRecord record) => record.id,
              builder: _recordNode,
            ),
          ],
        ),
        JsonData('route_layers', snapshot.routeLayers),
        Sequence(
          'errors',
          children: <Component>[
            Each<ErrorEntry>(
              readErrors(),
              keyOf: (ErrorEntry entry) => entry.seq,
              builder: _errorNode,
            ),
          ],
        ),
      ],
    );
  }
}

/// One semantics record, compared by its content.
///
/// Each capture makes new maps, and two maps are never `==`. This wrapper is
/// equal to another when their members are, so that [Each] keeps the component
/// of a record that did not change.
final class _SemanticsRecord {
  const _SemanticsRecord(this.members);

  /// The record as the capture wrote it.
  final Map<String, Object> members;

  /// The id the record keeps from one capture to the next.
  Object get id => members['id']!;

  @override
  bool operator ==(Object other) =>
      other is _SemanticsRecord && _sameContent(members, other.members);

  @override
  int get hashCode => id.hashCode;
}

/// Whether [a] and [b] are equal, with lists and maps compared by what they
/// hold, at every depth.
bool _sameContent(Object? a, Object? b) {
  if (a is List<Object?> && b is List<Object?>) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!_sameContent(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map<Object?, Object?> && b is Map<Object?, Object?>) {
    if (a.length != b.length) return false;
    for (final MapEntry<Object?, Object?>(:Object? key, :Object? value)
        in a.entries) {
      if (!b.containsKey(key) || !_sameContent(value, b[key])) return false;
    }
    return true;
  }
  return a == b;
}

/// Shows the members of [record] in the order of its own map.
///
/// Each member has a key, because members come and go: matched by position, one
/// would turn into another.
Component _recordNode(_SemanticsRecord record, Key key) => Node(
  'node',
  key: key,
  children: <Component>[
    for (final MapEntry<String, Object>(key: String name, :Object value)
        in record.members.entries)
      if (value is List<Object?> || value is Map<Object?, Object?>)
        JsonData(name, value, key: ValueKey<String>(name))
      else
        Field(name, value, key: ValueKey<String>(name)),
  ],
);

/// Shows the members of [entry] in the order [ErrorEntry.toJson] writes them.
Component _errorNode(ErrorEntry entry, Key key) => Node(
  'error',
  key: key,
  children: <Component>[
    Field('seq', entry.seq),
    Field('message', entry.message),
    JsonData('frames', entry.frames),
    Field('wallClockOffsetMs', entry.wallClockOffsetMs),
  ],
);
