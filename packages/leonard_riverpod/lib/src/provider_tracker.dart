import 'package:genesis_tree/genesis_tree.dart' show StateNotifier;

/// One state change of a provider, as `recent_state_changes` shows it.
final class StateChange {
  /// The change with this [number], of the provider [providerId] at [atTurn].
  const StateChange({
    required this.number,
    required this.providerId,
    required this.atTurn,
  });

  /// Which change this is, counted from 1. It is the key of the change and is
  /// not shown.
  final int number;

  /// The id of the provider that changed.
  final String providerId;

  /// The turn the change is stamped with.
  final int atTurn;
}

/// What the Riverpod perception shows, as one immutable value.
final class TrackedProviders {
  /// Holds the given lists, which nothing may change afterwards.
  const TrackedProviders({
    this.initialized = false,
    this.providerIds = const <String>[],
    this.changes = const <StateChange>[],
  });

  /// Whether the extension is initialized. Nothing is shown before that.
  final bool initialized;

  /// The ids of the live providers, in the order the observer met them.
  final List<String> providerIds;

  /// The recent state changes, oldest first.
  final List<StateChange> changes;
}

/// Holds the [TrackedProviders] that the Riverpod perception watches.
///
/// The provider observer writes it when the container reports, and the
/// extension writes whether it is initialized.
final class ProviderTracker extends StateNotifier<TrackedProviders> {
  /// Starts uninitialized and empty, and keeps the last [capacity] changes.
  ProviderTracker({this.capacity = 16}) : super(const TrackedProviders());

  /// How many changes are kept.
  final int capacity;

  // The number of the last change. It is never set back, so a change recorded
  // after a clear does not take the key of an earlier one.
  int _lastNumber = 0;

  /// Says whether the extension is initialized.
  void setInitialized(bool value) => _set(initialized: value);

  /// Adds [id] to the live providers. One that is there keeps its place.
  void addProvider(String id) {
    if (state.providerIds.contains(id)) return;
    _set(providerIds: <String>[...state.providerIds, id]);
  }

  /// Takes [id] out of the live providers, if it is there.
  void removeProvider(String id) {
    if (!state.providerIds.contains(id)) return;
    _set(
      providerIds: <String>[
        for (final String other in state.providerIds)
          if (other != id) other,
      ],
    );
  }

  /// Records a change of the provider [providerId], and drops the oldest
  /// change when there are more than [capacity].
  void record(String providerId, {int atTurn = 0}) {
    final List<StateChange> changes = <StateChange>[
      ...state.changes,
      StateChange(
        number: ++_lastNumber,
        providerId: providerId,
        atTurn: atTurn,
      ),
    ];
    if (changes.length > capacity) changes.removeAt(0);
    _set(changes: changes);
  }

  /// Forgets every live provider and every change.
  void clear() =>
      _set(providerIds: const <String>[], changes: const <StateChange>[]);

  // Sets a new state, which takes over each member that is not given.
  void _set({
    bool? initialized,
    List<String>? providerIds,
    List<StateChange>? changes,
  }) => state = TrackedProviders(
    initialized: initialized ?? state.initialized,
    providerIds: List<String>.unmodifiable(providerIds ?? state.providerIds),
    changes: List<StateChange>.unmodifiable(changes ?? state.changes),
  );
}
