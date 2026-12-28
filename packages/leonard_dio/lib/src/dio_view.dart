library;

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:leonard_flutter/contract.dart' show ObservationTime;

import 'dio_tracker.dart';
import 'tracked_request.dart';

/// Shows the requests of the [DioTracker] above it, and nothing while it holds
/// none.
///
/// It is built when a request started or ended, and not for an observation as
/// such.
class DioView extends StatelessComponent {
  /// Reads the nearest [DioState].
  const DioView({super.key});

  @override
  Component build(BuildContext context) {
    final DioState state = context.watch<DioState>();
    if (state.inFlight.isEmpty && state.completed.isEmpty) {
      return const Fragment();
    }
    return Node(
      'dio',
      children: <Component>[
        Sequence(
          'in_flight',
          children: <Component>[
            Each<TrackedRequest>(
              state.inFlight,
              keyOf: (TrackedRequest request) => request.id,
              builder: (TrackedRequest request, Key key) =>
                  InFlightRequestView(request, key: key),
            ),
          ],
        ),
        Sequence(
          'recent_completed',
          children: <Component>[
            Each<CompletedRequest>(
              state.completed,
              keyOf: (CompletedRequest request) => request.number,
              builder: (CompletedRequest request, Key key) =>
                  CompletedRequestView(request, key: key),
            ),
          ],
        ),
      ],
    );
  }
}

/// Shows one request in flight. It is built for each observation, since the
/// time the request has taken depends on the moment of the read.
class InFlightRequestView extends StatelessComponent {
  /// Shows [request].
  const InFlightRequestView(this.request, {super.key});

  /// The request to show.
  final TrackedRequest request;

  @override
  Component build(BuildContext context) {
    context.watch<ObservationTime>();
    // The observation only says when to build. The time itself comes from the
    // clock that stamped the start of the request: an elapsed time is right
    // only when both of its ends are read from one clock.
    final int elapsed = request.elapsedMs(context.watch<DioTracker>().now());
    return Node(
      'request',
      children: <Component>[
        Field('id', request.id),
        Field('method', request.method),
        Field('host', request.host),
        Field('path', request.path),
        Field('elapsed_ms', elapsed),
        Field('est_remaining_ms', _estRemaining(elapsed)),
      ],
    );
  }

  static int _estRemaining(int elapsedMs) =>
      elapsedMs >= 600 ? 100 : 600 - elapsedMs;
}

/// Shows one completed request, which never changes.
class CompletedRequestView extends StatelessComponent {
  /// Shows [request].
  const CompletedRequestView(this.request, {super.key});

  /// The request to show.
  final CompletedRequest request;

  @override
  Component build(BuildContext context) => Node(
    'request',
    children: <Component>[
      Field('id', request.id),
      Field('method', request.method),
      Field('host', request.host),
      Field('path', request.path),
      Field('status', request.status),
      Field('duration_ms', request.durationMs),
    ],
  );
}
