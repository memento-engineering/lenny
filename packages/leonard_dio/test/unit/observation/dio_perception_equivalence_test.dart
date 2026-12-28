library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:leonard_dio/leonard_dio.dart';
import 'package:leonard_flutter/contract.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genesis_tree/genesis_tree.dart' as genesis;

class _HangingAdapter implements HttpClientAdapter {
  final Map<String, Completer<ResponseBody>> pending =
      <String, Completer<ResponseBody>>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<dynamic>? cancelFuture,
  ) {
    final String id = options.extra['_explorationDioId'] as String;
    final Completer<ResponseBody> c = Completer<ResponseBody>();
    pending[id] = c;
    return c.future;
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _pumpUntil(
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 1),
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('predicate never satisfied', timeout);
    }
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

/// Reads [extension] once through an [ObservationTree], as a host does. Null when
/// it shows nothing, and a failure of the test when anything was logged.
Map<String, Object?>? _harvestFragmentOrNull(LeonardDioExtension extension) {
  final List<String> logged = <String>[];
  final ObservationTree tree = ObservationTree(
    sources: <String, genesis.Component Function()>{
      'dio': extension.buildPerception,
    },
    log: logged.add,
  );
  try {
    final Map<String, Object?>? fragment = tree.read()['dio'];
    expect(logged, isEmpty);
    return fragment;
  } finally {
    tree.dispose();
  }
}

Map<String, Object?> _harvestFragment(LeonardDioExtension extension) =>
    _harvestFragmentOrNull(extension)!;

/// The dio fragment of the committed golden, from the package or the root.
Map<String, Object?> _goldenFragment() {
  const String name = 'leonard_flutter/test/goldens/dio.observation.json';
  final File file = <String>[
    '../$name',
    'packages/$name',
  ].map(File.new).firstWhere((File candidate) => candidate.existsSync());
  final Map<String, Object?> golden =
      jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
  return (golden['extensions']! as Map<String, Object?>)['dio']!
      as Map<String, Object?>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'completed request: perception fragment surfaces the completion',
    () async {
      final _HangingAdapter adapter = _HangingAdapter();
      final Dio testDio = Dio()..httpClientAdapter = adapter;
      final LeonardDioExtension extension = LeonardDioExtension(testDio);
      await extension.initialize(ExtensionContext(namespace: 'dio'));

      final Future<Response<dynamic>> req = testDio
          .get<dynamic>('https://api.example.com/users')
          .catchError(
            (Object _) =>
                Response<dynamic>(requestOptions: RequestOptions(path: '')),
          );

      await _pumpUntil(() => adapter.pending.isNotEmpty);
      expect(adapter.pending, hasLength(1));

      adapter.pending.values.first.complete(
        ResponseBody.fromString('{"data":[]}', 200),
      );
      try {
        await req;
      } catch (_) {}

      final Map<String, Object?> perceptionFrag = _harvestFragment(extension);
      expect(perceptionFrag['in_flight'], isEmpty);
      final Map<String, Object?> completed =
          (perceptionFrag['recent_completed']! as List).single
              as Map<String, Object?>;
      expect(completed['host'], 'api.example.com');
      expect(completed['path'], '/users');
      expect(completed['status'], 200);

      // The values differ from run to run. The members and their order do not.
      final Map<String, Object?> golden = _goldenFragment();
      final Map<String, Object?> goldenCompleted =
          (golden['recent_completed']! as List<Object?>).single!
              as Map<String, Object?>;
      expect(perceptionFrag.keys, orderedEquals(golden.keys));
      expect(completed.keys, orderedEquals(goldenCompleted.keys));

      await extension.dispose();
    },
  );

  test('idle state: the perception shows nothing', () async {
    final _HangingAdapter adapter = _HangingAdapter();
    final Dio testDio = Dio()..httpClientAdapter = adapter;
    final LeonardDioExtension extension = LeonardDioExtension(testDio);
    await extension.initialize(ExtensionContext(namespace: 'dio'));

    // No request was sent.
    expect(_harvestFragmentOrNull(extension), isNull);
    expect(adapter.pending, isEmpty);
    await extension.dispose();
  });
}
