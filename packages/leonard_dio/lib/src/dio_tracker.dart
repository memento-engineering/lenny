library;

import 'package:genesis_tree/genesis_tree.dart';

import 'tracked_request.dart';

/// The requests a [DioTracker] holds at one moment. It never changes once it
/// is made.
final class DioState {
  /// Copies both lists.
  DioState({
    required List<TrackedRequest> inFlight,
    required List<CompletedRequest> completed,
  }) : inFlight = List<TrackedRequest>.unmodifiable(inFlight),
       completed = List<CompletedRequest>.unmodifiable(completed);

  /// The state before the first request.
  const DioState.none()
    : inFlight = const <TrackedRequest>[],
      completed = const <CompletedRequest>[];

  /// The requests in flight, in the order they started. No two have one id.
  final List<TrackedRequest> inFlight;

  /// The last completed requests, oldest first and at most eight. Two may have
  /// one id, and no two have one [CompletedRequest.number].
  final List<CompletedRequest> completed;
}

/// Holds the requests in flight and the last few that completed.
///
/// The interceptor tells it when a request starts and when one ends. A request
/// is the same object for as long as this holds it.
///
/// It holds no resource, so nobody has to dispose it. A request may still
/// complete after the extension was disposed, and is recorded as any other.
final class DioTracker extends StateNotifier<DioState> {
  /// Holds no request, and reads each time from [clock], or from
  /// [DateTime.now] when none is given.
  DioTracker({DateTime Function()? clock})
    : now = clock ?? DateTime.now,
      super(const DioState.none());

  static const int _ringSize = 8;

  /// The clock that stamps the start of a request and measures how long it
  /// took.
  final DateTime Function() now;

  int _completions = 0;

  /// The requests held now.
  DioState get current => state;

  /// Records that [request] started. It takes the place of a request in flight
  /// with the same id, at the same position.
  void start(TrackedRequest request) {
    final List<TrackedRequest> inFlight = state.inFlight.toList();
    final int held = _indexOf(request.id);
    if (held < 0) {
      inFlight.add(request);
    } else {
      inFlight[held] = request;
    }
    state = DioState(inFlight: inFlight, completed: state.completed);
  }

  /// Records that the request in flight with [id] ended with [status], which is
  /// null when there was no response. Changes nothing when none has that id.
  void complete(String id, int? status) {
    final int held = _indexOf(id);
    if (held < 0) return;
    final List<TrackedRequest> inFlight = state.inFlight.toList();
    final TrackedRequest request = inFlight.removeAt(held);
    final List<CompletedRequest> completed = <CompletedRequest>[
      ...state.completed,
      CompletedRequest(
        number: _completions++,
        id: request.id,
        method: request.method,
        host: request.host,
        path: request.path,
        status: status,
        durationMs: request.elapsedMs(now()),
      ),
    ];
    while (completed.length > _ringSize) {
      completed.removeAt(0);
    }
    state = DioState(inFlight: inFlight, completed: completed);
  }

  // Where the request in flight with [id] stands, or -1.
  int _indexOf(String id) =>
      state.inFlight.indexWhere((TrackedRequest request) => request.id == id);
}
