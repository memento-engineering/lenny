import 'package:leonard_flutter/src/errors/error_ring_buffer.dart';
import 'package:leonard_flutter/src/observation/core_fragment.dart';
import 'package:leonard_flutter/src/observation/observation_request.dart';
import 'package:leonard_flutter/src/observation/stability_metadata.dart';
import 'package:flutter_test/flutter_test.dart';

StabilityMetadata _stub() => const StabilityMetadata(
  policy: StabilityPolicy.actionRelative,
  terminatedBy: TerminatedBy.idle,
  durationMs: 16,
  frameworkBusy: <String, Object?>{},
  extensionsBusy: <ExtensionBusy>[],
  settled: true,
);

/// Compute the core fragment values and project them to the legacy map.
Future<Map<String, Object?>> _coreMap({
  required Future<List<Map<String, Object>>> Function() captureSemantics,
  required List<ErrorEntry> Function() readErrors,
  required StabilityMetadata stability,
  required bool includeScreenshot,
  required Future<String?> Function()? captureScreenshot,
  List<String> Function()? routeStackProvider,
  List<Map<String, Object?>> Function()? routeLayersProvider,
}) async {
  final CoreFragmentValues values = await computeCoreFragmentValues(
    captureSemantics: captureSemantics,
    readErrors: readErrors,
    stability: stability,
    includeScreenshot: includeScreenshot,
    captureScreenshot: captureScreenshot,
    routeStackProvider: routeStackProvider,
    routeLayersProvider: routeLayersProvider,
  );
  return values.toMap();
}

void main() {
  group('computeCoreFragmentValues', () {
    test('contains semantics, routes, errors, stability', () async {
      final Map<String, Object?> core = await _coreMap(
        captureSemantics: () async => <Map<String, Object>>[
          <String, Object>{'id': 1, 'role': 'button'},
        ],
        readErrors: () => const <ErrorEntry>[],
        stability: _stub(),
        includeScreenshot: false,
        captureScreenshot: null,
        routeStackProvider: () => <String>['/'],
      );
      expect(
        core.keys,
        containsAll(<String>['semantics', 'routes', 'errors', 'stability']),
      );
      expect(core['routes'], <String>['/']);
      expect((core['semantics']! as List<dynamic>).single, <String, Object>{
        'id': 1,
        'role': 'button',
      });
      expect(core.containsKey('screenshot_png_b64'), isFalse);
    });

    test('route_layers carries the provider output, after routes, read after '
        'the semantics capture', () async {
      final List<String> order = <String>[];
      final Map<String, Object?> core = await _coreMap(
        captureSemantics: () async {
          order.add('semantics');
          return const <Map<String, Object>>[];
        },
        readErrors: () => const <ErrorEntry>[],
        stability: _stub(),
        includeScreenshot: false,
        captureScreenshot: null,
        routeStackProvider: () => const <String>[],
        routeLayersProvider: () {
          order.add('layers');
          return <Map<String, Object?>>[
            <String, Object?>{'node': 3, 'name': 'Home'},
          ];
        },
      );
      expect(order, <String>['semantics', 'layers']);
      expect(core['route_layers'], <Map<String, Object?>>[
        <String, Object?>{'node': 3, 'name': 'Home'},
      ]);
      expect(
        core.keys.toList().indexOf('route_layers'),
        core.keys.toList().indexOf('routes') + 1,
      );
    });

    test('route_layers is empty without a provider', () async {
      final Map<String, Object?> core = await _coreMap(
        captureSemantics: () async => const <Map<String, Object>>[],
        readErrors: () => const <ErrorEntry>[],
        stability: _stub(),
        includeScreenshot: false,
        captureScreenshot: null,
        routeStackProvider: () => const <String>[],
      );
      expect(core['route_layers'], isEmpty);
    });

    test('omits screenshot_png_b64 when includeScreenshot is false', () async {
      bool called = false;
      final Map<String, Object?> core = await _coreMap(
        captureSemantics: () async => const <Map<String, Object>>[],
        readErrors: () => const <ErrorEntry>[],
        stability: _stub(),
        includeScreenshot: false,
        captureScreenshot: () async {
          called = true;
          return 'IGNORED';
        },
        routeStackProvider: () => const <String>[],
      );
      expect(core.containsKey('screenshot_png_b64'), isFalse);
      expect(called, isFalse);
    });

    test(
      'includes screenshot_png_b64 when flag true and capture returns',
      () async {
        final Map<String, Object?> core = await _coreMap(
          captureSemantics: () async => const <Map<String, Object>>[],
          readErrors: () => const <ErrorEntry>[],
          stability: _stub(),
          includeScreenshot: true,
          captureScreenshot: () async => 'b64data',
          routeStackProvider: () => const <String>[],
        );
        expect(core['screenshot_png_b64'], 'b64data');
      },
    );

    test('routes empty list when no Navigator (provider returns [])', () async {
      final Map<String, Object?> core = await _coreMap(
        captureSemantics: () async => const <Map<String, Object>>[],
        readErrors: () => const <ErrorEntry>[],
        stability: _stub(),
        includeScreenshot: false,
        captureScreenshot: null,
        routeStackProvider: () => const <String>[],
      );
      expect(core['routes'], <String>[]);
    });

    test('every ring entry is projected to JSON', () async {
      final ErrorRingBuffer ring = ErrorRingBuffer(
        capacity: 4,
        sessionClock: Stopwatch()..start(),
      );
      ring.add('boom', null);
      ring.add('bang', null);
      final Map<String, Object?> core = await _coreMap(
        captureSemantics: () async => const <Map<String, Object>>[],
        readErrors: () => ring.entries,
        stability: _stub(),
        includeScreenshot: false,
        captureScreenshot: null,
        routeStackProvider: () => const <String>[],
      );
      expect(core['errors'], <Map<String, Object?>>[
        for (final ErrorEntry e in ring.entries) e.toJson(),
      ]);
      expect(
        (core['errors']! as List<Map<String, Object?>>).map(
          (Map<String, Object?> e) => e['message'],
        ),
        <String>['boom', 'bang'],
      );
    });
  });
}
