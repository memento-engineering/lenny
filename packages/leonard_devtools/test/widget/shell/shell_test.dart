import 'dart:async';

import 'package:leonard_agent/leonard_agent.dart'
    show
        BindingNotInitializedError,
        ExtensionManifestEntry,
        LeonardSession,
        TrajectoryRecord,
        TurnRecord;
import 'package:leonard_devtools/src/leonard_shell.dart';
import 'package:leonard_devtools/src/manifest_probe.dart';
import 'package:leonard_devtools/src/observation/observation_panel_controller.dart'
    show ObservationLoader;
import 'package:leonard_devtools/src/panels/timeline_panel_mount.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ManifestProbe _staticProbe(List<ExtensionManifestEntry> extensions) {
  return () async => extensions;
}

ManifestProbe _throwingProbe(Object error) {
  return () async => throw error;
}

Future<LeonardSession> _noSession() async =>
    throw StateError('no session in this test');

Future<Map<String, Object?>> _noObservation({String? since}) async =>
    throw StateError('no observation in this test');

const TurnRecord _liveTurn = TurnRecord(
  index: 0,
  observation: <String, dynamic>{
    'core': <String, dynamic>{},
    'extensions': <String, dynamic>{},
  },
  stability: <String, dynamic>{},
  proposedAction: <String, dynamic>{'tool': 'core.done'},
  validation: <String, dynamic>{'ok': true},
  executedAction: <String, dynamic>{
    'tool': 'core.done',
    'args': <String, dynamic>{},
  },
  diff: <String, dynamic>{},
  modelMetadata: <String, dynamic>{},
);

void main() {
  testWidgets('binding missing renders prompt.bindingNotDetected', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LeonardShell(
          manifestProbe: _throwingProbe(BindingNotInitializedError()),
          sessionFactory: _noSession,
          observationLoader: _noObservation,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('prompt.bindingNotDetected')), findsOneWidget);
    expect(find.byKey(const Key('prompt.goal')), findsNothing);
  });

  testWidgets('loading state shows spinner', (tester) async {
    final completer = Completer<List<ExtensionManifestEntry>>();
    Future<List<ExtensionManifestEntry>> probe() => completer.future;

    await tester.pumpWidget(
      MaterialApp(
        home: LeonardShell(
          manifestProbe: probe,
          sessionFactory: _noSession,
          observationLoader: _noObservation,
        ),
      ),
    );
    // Pump once — the probe future is pending.
    await tester.pump();

    expect(find.byKey(const Key('prompt.manifestLoading')), findsOneWidget);

    // Drain by completing.
    completer.complete(const <ExtensionManifestEntry>[]);
    await tester.pumpAndSettle();
  });

  testWidgets('probeRetrigger change triggers re-probe', (tester) async {
    var calls = 0;
    Future<List<ExtensionManifestEntry>> probe() async {
      calls += 1;
      return const <ExtensionManifestEntry>[];
    }

    final notifier = ValueNotifier<int>(0);
    await tester.pumpWidget(
      MaterialApp(
        home: LeonardShell(
          manifestProbe: probe,
          sessionFactory: _noSession,
          observationLoader: _noObservation,
          probeRetrigger: notifier,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, 1);

    notifier.value = 1;
    await tester.pumpAndSettle();
    expect(calls, 2);
  });

  testWidgets('idle screen shows idle hint before session starts', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LeonardShell(
          manifestProbe: _staticProbe(const []),
          sessionFactory: _noSession,
          observationLoader: _noObservation,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('transcript.idle')), findsOneWidget);
  });

  testWidgets('shows runStatus.idle chip before session starts', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LeonardShell(
          manifestProbe: _staticProbe(const []),
          sessionFactory: _noSession,
          observationLoader: _noObservation,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('runStatus.idle')), findsOneWidget);
  });

  testWidgets('builds with ambient start tab alignment', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Theme(
          data: ThemeData(
            tabBarTheme: const TabBarThemeData(
              tabAlignment: TabAlignment.start,
            ),
          ),
          child: LeonardShell(
            manifestProbe: _staticProbe(const <ExtensionManifestEntry>[]),
            sessionFactory: _noSession,
            observationLoader: _noObservation,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    final TabBar tabBar = tester.widget<TabBar>(find.byType(TabBar));
    expect(tabBar.isScrollable, isTrue);
    expect(find.text('Conversation'), findsOneWidget);
    expect(find.text('Timeline'), findsOneWidget);
    expect(find.text('Observation'), findsOneWidget);
  });

  testWidgets('offers conversation, timeline, and observation modes', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LeonardShell(
          manifestProbe: _staticProbe(const []),
          sessionFactory: _noSession,
          observationLoader: _noObservation,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.text('Conversation'), findsOneWidget);
    expect(find.text('Timeline'), findsOneWidget);
    expect(find.text('Observation'), findsOneWidget);
    await tester.tap(find.text('Timeline'));
    await tester.pumpAndSettle();
    expect(find.byType(TimelinePanelMount), findsOneWidget);
  });

  testWidgets('TimelinePanelMount rebinds to a post-Start stream', (
    tester,
  ) async {
    final ValueNotifier<Stream<TrajectoryRecord>?> trajectory =
        ValueNotifier<Stream<TrajectoryRecord>?>(null);
    final StreamController<TrajectoryRecord> controller =
        StreamController<TrajectoryRecord>.broadcast();
    addTearDown(trajectory.dispose);
    addTearDown(controller.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<Stream<TrajectoryRecord>?>(
            valueListenable: trajectory,
            builder: (context, stream, _) =>
                TimelinePanelMount(trajectoryStream: stream),
          ),
        ),
      ),
    );
    await tester.pump();

    trajectory.value = controller.stream;
    await tester.pump();
    controller.add(_liveTurn);
    await tester.pump();
    await tester.pump();

    expect(find.text('#0 core.done()'), findsOneWidget);
  });

  testWidgets('goal field is visible in the composer', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LeonardShell(
          manifestProbe: _staticProbe(const []),
          sessionFactory: _noSession,
          observationLoader: _noObservation,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('prompt.goal')), findsOneWidget);
  });

  testWidgets('no context meter before session starts', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LeonardShell(
          manifestProbe: _staticProbe(const []),
          sessionFactory: _noSession,
          observationLoader: _noObservation,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('contextMeter.text')), findsNothing);
  });

  testWidgets('the third tab reads Observation', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LeonardShell(
          manifestProbe: _staticProbe(const []),
          sessionFactory: _noSession,
          observationLoader: _noObservation,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final TabBar tabs = tester.widget<TabBar>(find.byType(TabBar));
    expect(
      <String?>[for (final Widget tab in tabs.tabs) (tab as Tab).text],
      <String>['Conversation', 'Timeline', 'Observation'],
    );
  });

  group('Observation mode', () {
    const Map<String, Object?> observation = <String, Object?>{
      'value': <String, Object?>{
        'revision': 'k-1',
        'document': <String, Object?>{
          'counter': <String, Object?>{'count': 0},
        },
      },
    };

    Widget shell(ObservationLoader loader) => MaterialApp(
      home: LeonardShell(
        manifestProbe: _staticProbe(const []),
        sessionFactory: _noSession,
        observationLoader: loader,
      ),
    );

    // Bounded pumps: a spinner animates forever, so pumpAndSettle would never
    // settle.
    Future<void> openTab(WidgetTester tester, String name) async {
      await tester.tap(find.text(name));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('makes no call before its tab is opened, and exactly one '
        'then', (tester) async {
      final List<Completer<Map<String, Object?>>> calls =
          <Completer<Map<String, Object?>>>[];
      await tester.pumpWidget(
        shell(({String? since}) {
          expect(since, isNull);
          calls.add(Completer<Map<String, Object?>>());
          return calls.last.future;
        }),
      );
      await tester.pumpAndSettle();
      // Conversation is the first tab.
      expect(calls, isEmpty);

      await openTab(tester, 'Observation');
      expect(calls, hasLength(1));
      expect(find.byKey(const Key('observation.loading')), findsOneWidget);

      calls.single.complete(observation);
      await tester.pumpAndSettle();
      expect(calls, hasLength(1));
      expect(find.byKey(const Key('observation.tree')), findsOneWidget);
      expect(
        find.byKey(const Key('observation.node./counter')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('observation.loading')), findsNothing);
    });

    testWidgets(
      'switching back to Conversation retains the transcript and composer',
      (tester) async {
        final Completer<Map<String, Object?>> pending =
            Completer<Map<String, Object?>>();
        await tester.pumpWidget(shell(({String? since}) => pending.future));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('transcript.idle')), findsOneWidget);

        await openTab(tester, 'Observation');
        expect(find.byKey(const Key('observation.loading')), findsOneWidget);

        await openTab(tester, 'Conversation');
        expect(find.byKey(const Key('transcript.idle')), findsOneWidget);
        expect(find.byKey(const Key('prompt.goal')), findsOneWidget);
        expect(find.byKey(const Key('runStatus.idle')), findsOneWidget);

        // The panel is gone, and its reply comes to nobody.
        pending.complete(observation);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
