library;

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:leonard_flutter/contract.dart' show ObservationTime;

import 'dio_tracking_interceptor.dart';
import 'tracked_request.dart';

/// Shows the requests the interceptor tracks, and nothing while it has none.
///
/// It stays mounted and is built at each observation, since the time a request
/// has taken depends on the moment of the read. That time comes from the clock
/// the interceptor stamps the start of a request with, so the two agree.
class DioPerception extends StatelessComponent {
  /// Reads the given interceptor by the given clock.
  const DioPerception(this._interceptor, this._clock);

  final DioTrackingInterceptor _interceptor;
  final DateTime Function() _clock;

  @override
  Component build(BuildContext ctx) {
    ctx.watch<ObservationTime>();
    final List<TrackedRequest> inFlight = _interceptor.inFlight.values.toList();
    final List<CompletedRequest> recent = _interceptor.recentCompleted;
    if (inFlight.isEmpty && recent.isEmpty) return const Fragment();
    final DateTime now = _clock();
    return Node(
      'dio',
      children: <Component>[
        JsonData('in_flight', <Map<String, Object?>>[
          for (final TrackedRequest t in inFlight)
            <String, Object?>{
              'id': t.id,
              'method': t.method,
              'host': t.host,
              'path': t.path,
              'elapsed_ms': t.elapsedMs(now),
              'est_remaining_ms': _estRemaining(t.elapsedMs(now)),
            },
        ]),
        JsonData('recent_completed', <Map<String, Object?>>[
          for (final CompletedRequest c in recent) c.toJson(),
        ]),
      ],
    );
  }

  static int _estRemaining(int elapsedMs) =>
      elapsedMs >= 600 ? 100 : 600 - elapsedMs;
}
