import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'provider_tracker.dart';

/// Provider id derivation: `provider.name` when present and non-empty,
/// else the provider's runtimeType. Mirrors PRD §6.4 — the
/// label-or-type identifier surfaced to the agent.
String providerIdOf(ProviderBase<Object?> p) {
  final l = p.name;
  return (l != null && l.isNotEmpty) ? l : p.runtimeType.toString();
}

/// `ProviderObserver` that tracks the live providers of a container and its
/// most recent state changes.
///
/// The notifier [tracker] holds what the perception shows, and this observer
/// writes it when the container reports. The observer knows no turns, so each
/// change it records is stamped with turn 0.
///
/// Hosts MUST install this on their `ProviderContainer(observers: [...])`
/// for the extension to surface anything via its perception fragment.
class LeonardProviderObserver extends ProviderObserver {
  /// Keeps the last [ringCapacity] state changes.
  LeonardProviderObserver({int ringCapacity = 16})
    : _tracker = ProviderTracker(capacity: ringCapacity);

  final Map<String, ProviderBase<Object?>> _live =
      <String, ProviderBase<Object?>>{};
  final ProviderTracker _tracker;

  /// Read-only view of currently-live providers, keyed by provider id.
  Map<String, ProviderBase<Object?>> get live =>
      Map<String, ProviderBase<Object?>>.unmodifiable(_live);

  /// Holds the ids of the live providers and the recent changes, for the
  /// perception to watch.
  ProviderTracker get tracker => _tracker;

  /// Forgets every live provider and every change.
  void clear() {
    _live.clear();
    _tracker.clear();
  }

  @override
  void didAddProvider(
    ProviderBase<Object?> provider,
    Object? value,
    ProviderContainer container,
  ) {
    final String id = providerIdOf(provider);
    _live[id] = provider;
    _tracker.addProvider(id);
  }

  @override
  void didDisposeProvider(
    ProviderBase<Object?> provider,
    ProviderContainer container,
  ) {
    final String id = providerIdOf(provider);
    _live.remove(id);
    _tracker.removeProvider(id);
  }

  @override
  void didUpdateProvider(
    ProviderBase<Object?> provider,
    Object? previousValue,
    Object? newValue,
    ProviderContainer container,
  ) {
    _tracker.record(providerIdOf(provider));
  }
}
