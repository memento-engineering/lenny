import 'dart:collection';

import 'package:dio/dio.dart';

import 'dio_tracker.dart';
import 'tracked_request.dart';

/// Dio interceptor that tracks every request the host app issues, exposing
/// in-flight and a small ring buffer of recent completions.
class DioTrackingInterceptor extends Interceptor {
  DioTrackingInterceptor({DateTime Function()? clock})
    : tracker = DioTracker(clock: clock);

  static const String _idKey = '_explorationDioId';

  /// Holds the requests this interceptor saw.
  final DioTracker tracker;

  int _seq = 0;

  /// Read-only snapshot of in-flight requests keyed by id, in the order they
  /// started.
  UnmodifiableMapView<String, TrackedRequest> get inFlight =>
      UnmodifiableMapView<String, TrackedRequest>(<String, TrackedRequest>{
        for (final TrackedRequest request in tracker.current.inFlight)
          request.id: request,
      });

  /// Read-only snapshot of recent completions (oldest first).
  List<CompletedRequest> get recentCompleted => tracker.current.completed;

  String _idFor(RequestOptions o) {
    final existing = o.extra[_idKey];
    if (existing is String) return existing;
    final id = 'req_${_seq++}';
    o.extra[_idKey] = id;
    return id;
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final id = _idFor(options);
    tracker.start(
      TrackedRequest(
        id: id,
        method: options.method.toUpperCase(),
        host: options.uri.host,
        path: options.uri.path,
        startedAt: tracker.now(),
        cancelToken: options.cancelToken,
      ),
    );
    handler.next(options);
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    _complete(response.requestOptions, response.statusCode);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _complete(err.requestOptions, err.response?.statusCode);
    handler.next(err);
  }

  void _complete(RequestOptions opts, int? status) {
    final id = opts.extra[_idKey];
    if (id is! String) return;
    tracker.complete(id, status);
  }

  /// Cancel every tracked in-flight request via its [CancelToken]. Returns
  /// the number of requests that were in-flight at call time.
  int cancelAll() {
    final List<TrackedRequest> inFlight = tracker.current.inFlight;
    for (final t in inFlight) {
      try {
        t.cancelToken?.cancel('leonard_dio.cancel_in_flight');
      } catch (_) {
        // Best-effort cancellation; swallow per-token failures.
      }
    }
    return inFlight.length;
  }
}
