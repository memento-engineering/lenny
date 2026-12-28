library;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genesis_tree/data.dart' as genesis;
import 'package:genesis_tree/genesis_tree.dart' as genesis;
import 'package:leonard_dio/leonard_dio.dart';
import 'package:leonard_dio/src/dio_tracker.dart';
import 'package:leonard_dio/src/dio_tracking_interceptor.dart';
import 'package:leonard_dio/src/dio_view.dart';
import 'package:leonard_flutter/contract.dart';

const List<String> _completedMembers = <String>[
  'id',
  'method',
  'host',
  'path',
  'status',
  'duration_ms',
];

/// Collects what the tree reports, which would otherwise go to the zone.
final class _Owner extends genesis.BuildOwner {
  final List<genesis.TreeErrorDetails> reports = <genesis.TreeErrorDetails>[];

  @override
  void reportError(genesis.TreeErrorDetails details) => reports.add(details);
}

/// Keeps the perception of an extension mounted, as a host does, and drives the
/// interceptor directly, so nothing asynchronous runs between two observations.
final class _Harness {
  _Harness._(this._interceptor);

  static Future<_Harness> create() async {
    final Dio dio = Dio();
    late final _Harness harness;
    final LeonardDioExtension extension = LeonardDioExtension(
      dio,
      clock: () {
        harness.clockReads++;
        return harness._now;
      },
    );
    await extension.initialize(ExtensionContext(namespace: 'dio'));
    harness = _Harness._(
      dio.interceptors.whereType<DioTrackingInterceptor>().single,
    );
    harness._mount(extension);
    return harness;
  }

  final DioTrackingInterceptor _interceptor;
  final _Owner _owner = _Owner();
  final genesis.ChangePainter _painter = genesis.ChangePainter();
  late final genesis.TreeBinding _binding = genesis.TreeBinding(owner: _owner);
  late final ObservationClock _observations = ObservationClock(() => _now);
  DateTime _now = DateTime.utc(2026);

  /// How often the clock of the extension was read.
  int clockReads = 0;

  DioState get state => _interceptor.tracker.current;
  List<genesis.TreeErrorDetails> get reports => _owner.reports;

  void _mount(LeonardDioExtension extension) {
    addTearDown(() {
      _binding.dispose();
      _observations.dispose();
    });
    _binding.attachRoot(
      genesis.StateNotifierProvider<ObservationClock, ObservationTime>.value(
        value: _observations,
        child: genesis.Document(
          painter: _painter,
          child: extension.buildPerception(),
        ),
      ),
    );
  }

  void wait(int milliseconds) =>
      _now = _now.add(Duration(milliseconds: milliseconds));

  RequestOptions start(String path) =>
      startAgain(RequestOptions(path: 'https://api.example.com$path'));

  RequestOptions startAgain(RequestOptions options) {
    _interceptor.onRequest(options, RequestInterceptorHandler());
    return options;
  }

  void complete(RequestOptions options, {int status = 200}) =>
      _interceptor.onResponse(
        Response<dynamic>(requestOptions: options, statusCode: status),
        ResponseInterceptorHandler(),
      );

  /// Makes one observation and gives how often the clock was read in it, which
  /// is how often a request in flight was built: nothing else reads it then.
  int observe() {
    final int before = clockReads;
    _observations.tick();
    _binding.pump();
    return clockReads - before;
  }

  /// What changed since the last call.
  List<genesis.DataChange> take() => _painter.take().entries;

  List<Map<String, Object?>> shown(String list) {
    final Map<String, Object?> fragment =
        _painter.current!.toJson()! as Map<String, Object?>;
    return (fragment[list]! as List<Object?>).cast<Map<String, Object?>>();
  }

  /// What each mounted [T] built last. Every build of a view makes a new
  /// component, so the same object after an observation means that the view was
  /// not built for it.
  List<genesis.Component> built<T extends genesis.Component>() {
    final List<genesis.Component> found = <genesis.Component>[];
    void visit(genesis.Element element) {
      if (element.component is T) {
        found.add((element as genesis.BuildableElement).child!.component);
      }
      element.visitChildren(visit);
    }

    visit(_binding.rootElement!);
    return found;
  }
}

/// Matches a list of exactly the objects of [built], in order.
Matcher _sameObjects(List<genesis.Component> built) =>
    equals(<Matcher>[for (final genesis.Component c in built) same(c)]);

void main() {
  test('with completed requests only, a second observation builds no view and '
      'no request', () async {
    final _Harness h = await _Harness.create();
    h.complete(h.start('/a'));
    h.complete(h.start('/b'));
    h.observe();
    h.take();
    final List<genesis.Component> view = h.built<DioView>();
    final List<genesis.Component> completed = h.built<CompletedRequestView>();
    expect(view, hasLength(1));
    expect(completed, hasLength(2));

    h.wait(250);
    expect(h.observe(), 0);

    expect(h.built<DioView>(), _sameObjects(view));
    expect(h.built<CompletedRequestView>(), _sameObjects(completed));
    expect(h.take(), isEmpty);
    expect(h.reports, isEmpty);
  });

  test('a request in flight is built once for each observation, and nothing '
      'else is', () async {
    final _Harness h = await _Harness.create();
    h.complete(h.start('/done'));
    h.start('/slow');
    h.wait(100);
    expect(h.observe(), 1);
    expect(h.shown('in_flight').single['elapsed_ms'], 100);
    expect(h.shown('in_flight').single['est_remaining_ms'], 500);
    final List<genesis.Component> view = h.built<DioView>();
    final List<genesis.Component> completed = h.built<CompletedRequestView>();
    final List<genesis.Component> inFlight = h.built<InFlightRequestView>();
    expect(view, hasLength(1));
    expect(completed, hasLength(1));
    expect(inFlight, hasLength(1));

    h.wait(250);
    expect(h.observe(), 1);

    expect(h.shown('in_flight').single['elapsed_ms'], 350);
    expect(h.shown('in_flight').single['est_remaining_ms'], 250);
    expect(h.built<InFlightRequestView>().single, isNot(same(inFlight.single)));
    expect(h.built<DioView>(), _sameObjects(view));
    expect(h.built<CompletedRequestView>(), _sameObjects(completed));
    expect(h.reports, isEmpty);
  });

  test('the estimate of a request in flight stops at 100 ms once it has taken '
      '600 ms', () async {
    final _Harness h = await _Harness.create();
    h.start('/slow');
    int estimate() => h.shown('in_flight').single['est_remaining_ms']! as int;

    h.wait(599);
    h.observe();
    expect(estimate(), 1);

    h.wait(1);
    h.observe();
    expect(estimate(), 100);

    h.wait(5000);
    h.observe();
    expect(estimate(), 100);
    expect(h.reports, isEmpty);
  });

  test(
    'a request that completes leaves one list and joins the other',
    () async {
      final _Harness h = await _Harness.create();
      final RequestOptions options = h.start('/a');
      h.observe();
      h.take();

      h.complete(options);
      h.observe();

      final List<genesis.DataChange> changes = h.take();
      expect(changes, hasLength(2));
      expect(
        changes.whereType<genesis.DataRemoved>().single.parentPointer,
        '/dio/in_flight',
      );
      expect(
        changes.whereType<genesis.DataInserted>().single.parentPointer,
        '/dio/recent_completed',
      );
      expect(h.reports, isEmpty);
    },
  );

  test('a ninth completed request also removes the oldest', () async {
    final _Harness h = await _Harness.create();
    for (int n = 0; n < 8; n++) {
      h.complete(h.start('/n$n'));
    }
    final RequestOptions ninth = h.start('/n8');
    h.observe();
    h.take();

    h.complete(ninth);
    h.observe();

    final List<genesis.DataChange> changes = h.take();
    expect(changes, hasLength(3));
    final List<genesis.DataRemoved> removed = changes
        .whereType<genesis.DataRemoved>()
        .toList();
    expect(
      removed.map((genesis.DataRemoved change) => change.parentPointer),
      unorderedEquals(<String>['/dio/in_flight', '/dio/recent_completed']),
    );
    final genesis.DataRemoved oldest = removed.singleWhere(
      (genesis.DataRemoved change) =>
          change.parentPointer == '/dio/recent_completed',
    );
    expect(oldest.index, 0);
    expect(oldest.datum.toJson(), containsPair('path', '/n0'));
    final genesis.DataInserted inserted = changes
        .whereType<genesis.DataInserted>()
        .single;
    expect(inserted.parentPointer, '/dio/recent_completed');
    expect(inserted.datum.toJson(), containsPair('path', '/n8'));
    expect(h.reports, isEmpty);
  });

  test('options that are sent again show one entry for each completion, under '
      'one id', () async {
    final _Harness h = await _Harness.create();
    final RequestOptions options = h.start('/retried');
    h.wait(100);
    h.complete(options);
    h.observe();
    expect(h.shown('recent_completed'), hasLength(1));

    h.startAgain(options);
    h.wait(250);
    h.complete(options, status: 503);
    h.observe();

    final List<Map<String, Object?>> entries = h.shown('recent_completed');
    expect(entries, hasLength(2));
    expect(entries.first['id'], isA<String>());
    expect(entries.last['id'], entries.first['id']);
    expect(entries.map((Map<String, Object?> entry) => entry['status']), <int>[
      200,
      503,
    ]);
    expect(
      entries.map((Map<String, Object?> entry) => entry['duration_ms']),
      <int>[100, 250],
    );
    for (final Map<String, Object?> entry in entries) {
      expect(entry.keys, orderedEquals(_completedMembers));
    }
    expect(h.reports, isEmpty);
  });

  test('a start under an id in flight takes its place, and a completion whose '
      'id is not in flight changes nothing', () async {
    final _Harness h = await _Harness.create();
    final RequestOptions first = h.start('/first');
    h.start('/second');
    h.observe();
    List<Object?> ids() => <Object?>[
      for (final Map<String, Object?> entry in h.shown('in_flight'))
        entry['id'],
    ];
    final List<Object?> before = ids();
    expect(before, hasLength(2));

    h.wait(100);
    h.startAgain(first);
    h.observe();

    expect(ids(), before);
    expect(
      h
          .shown('in_flight')
          .map((Map<String, Object?> entry) => entry['elapsed_ms']),
      <int>[0, 100],
    );

    h.complete(first);
    h.observe();
    h.take();
    final DioState state = h.state;

    h.complete(first);
    expect(h.state, same(state));
    h.observe();

    expect(h.take(), isEmpty);
    expect(h.shown('recent_completed'), hasLength(1));
    expect(h.reports, isEmpty);
  });
}
