import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leonard_devtools/src/observation/observation_panel.dart';
import 'package:leonard_devtools/src/observation/observation_panel_controller.dart';

const Key _refresh = Key('observation.refresh');
const Key _refreshing = Key('observation.refreshing');
const Key _loading = Key('observation.loading');
const Key _error = Key('observation.error');
const Key _tree = Key('observation.tree');

/// Records each call, and leaves its reply to the test.
class _Host {
  final List<String?> sinces = <String?>[];
  final List<Completer<Map<String, Object?>>> _replies =
      <Completer<Map<String, Object?>>>[];

  Future<Map<String, Object?>> load({String? since}) {
    sinces.add(since);
    final Completer<Map<String, Object?>> reply =
        Completer<Map<String, Object?>>();
    _replies.add(reply);
    return reply.future;
  }

  /// Answers the last call with the observation [value].
  Future<void> answer(WidgetTester tester, Map<String, Object?> value) async {
    _replies.last.complete(<String, Object?>{'value': value});
    await _settle(tester);
  }

  /// Lets the last call throw.
  Future<void> fail(WidgetTester tester, String message) async {
    _replies.last.completeError(StateError(message));
    await _settle(tester);
  }
}

/// Lets a reply arrive. A progress indicator never settles, so this pumps by a
/// duration.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _press(WidgetTester tester) async {
  await tester.tap(find.byKey(_refresh));
  await _settle(tester);
}

const Map<String, Object?> _first = <String, Object?>{
  'revision': 'k-1',
  'document': <String, Object?>{
    'counter': <String, Object?>{'count': 0},
    'router': <String, Object?>{'route': '/home', 'depth': 1},
  },
};

/// What changed in the router alone, from the revision [base] on.
Map<String, Object?> _routeChanged(String revision, String base) =>
    <String, Object?>{
      'revision': revision,
      'base': base,
      'changes': <Object?>[
        <String, Object?>{
          'op': 'replace',
          'path': '/router/route',
          'value': '/items',
        },
      ],
    };

void main() {
  late _Host host;

  setUp(() => host = _Host());

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ObservationPanel(loader: host.load)),
      ),
    );
    await _settle(tester);
  }

  /// Opens the panel on [_first] with both namespaces open and the count
  /// selected.
  Future<void> openWithAPlace(WidgetTester tester) async {
    await open(tester);
    await host.answer(tester, _first);
    for (final String path in <String>['/counter', '/router']) {
      await tester.tap(find.byKey(Key('observation.toggle.$path')));
      await tester.pump();
    }
    await tester.tap(find.byKey(const Key('observation.node./counter/count')));
    await _settle(tester);
  }

  /// Expects the selection and the open branches of [openWithAPlace].
  void expectPlaceKept(WidgetTester tester, {String route = '"/home"'}) {
    expect(find.byKey(_tree), findsOneWidget);
    expect(find.byKey(_loading), findsNothing);
    expect(
      tester
          .widget<SelectableText>(
            find.byKey(const Key('observation.details.path')),
          )
          .data,
      '/counter/count',
    );
    expect(
      find.byKey(const Key('observation.node./counter/count')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('observation.node./router/route')),
        matching: find.text(route),
      ),
      findsOneWidget,
    );
  }

  String errorText(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(_error)).data!;

  testWidgets('reads once when it opens, and shows the tree', (tester) async {
    await open(tester);
    expect(host.sinces, <String?>[null]);
    expect(find.byKey(_loading), findsOneWidget);
    expect(find.byKey(_refreshing), findsNothing);
    expect(find.byKey(_tree), findsNothing);

    await host.answer(tester, _first);

    expect(find.byKey(_tree), findsOneWidget);
    expect(find.byKey(_loading), findsNothing);
    expect(find.byKey(_error), findsNothing);
    // No poll: nothing asks again by itself.
    await tester.pump(const Duration(minutes: 5));
    expect(host.sinces, <String?>[null]);
  });

  testWidgets('a refresh keeps the selection and the open branches, also while '
      'it loads', (tester) async {
    await openWithAPlace(tester);

    await _press(tester);
    expect(host.sinces, <String?>[null, 'k-1']);
    expect(find.byKey(_refreshing), findsOneWidget);
    expectPlaceKept(tester);

    await host.answer(tester, _routeChanged('k-2', 'k-1'));
    expect(find.byKey(_refreshing), findsNothing);
    expectPlaceKept(tester, route: '"/items"');
  });

  testWidgets('a call that throws keeps the tree and shows the error beside '
      'it until a refresh succeeds', (tester) async {
    await openWithAPlace(tester);
    final Offset place = tester.getTopLeft(find.byKey(_tree));

    await _press(tester);
    await host.fail(tester, 'gone');
    expectPlaceKept(tester);
    expect(errorText(tester), 'Bad state: gone');
    expect(find.byKey(_refreshing), findsNothing);
    expect(tester.getTopLeft(find.byKey(_tree)), place);

    // The error stays while the next refresh loads.
    await _press(tester);
    expect(host.sinces, <String?>[null, 'k-1', 'k-1']);
    expect(errorText(tester), 'Bad state: gone');
    expectPlaceKept(tester);

    await host.answer(tester, _routeChanged('k-2', 'k-1'));
    expect(find.byKey(_error), findsNothing);
    expectPlaceKept(tester, route: '"/items"');
  });

  testWidgets('a second reply that cannot be used keeps the tree and shows the '
      'error beside it until a refresh succeeds', (tester) async {
    await openWithAPlace(tester);

    await _press(tester);
    await host.answer(tester, _routeChanged('k-3', 'k-2'));
    expect(host.sinces, <String?>[null, 'k-1', null]);
    expect(find.byKey(_refreshing), findsOneWidget);
    await host.answer(tester, _routeChanged('k-3', 'k-2'));
    expect(host.sinces, hasLength(3));
    expectPlaceKept(tester);
    expect(
      errorText(tester),
      'The host sent an observation that cannot be read.',
    );

    await _press(tester);
    await host.answer(tester, _routeChanged('k-2', 'k-1'));
    expect(find.byKey(_error), findsNothing);
    expectPlaceKept(tester, route: '"/items"');
  });

  testWidgets('a long error does not move the tree', (tester) async {
    await openWithAPlace(tester);
    final Offset place = tester.getTopLeft(find.byKey(_tree));

    await _press(tester);
    await host.fail(tester, 'gone\n' * 40);

    expect(tester.takeException(), isNull);
    expect(tester.getTopLeft(find.byKey(_tree)), place);
  });

  testWidgets('a first load that fails shows the error alone, and a retry the '
      'spinner alone', (tester) async {
    void expectOnly(Key shown) {
      for (final Key key in <Key>[_loading, _error, _tree]) {
        expect(
          find.byKey(key),
          key == shown ? findsOneWidget : findsNothing,
          reason: '$key',
        );
      }
      expect(find.byKey(_refreshing), findsNothing);
    }

    await open(tester);
    expectOnly(_loading);
    await host.fail(tester, 'not yet');
    expectOnly(_error);
    expect(errorText(tester), 'Bad state: not yet');

    await _press(tester);
    expectOnly(_loading);
    expect(find.textContaining('not yet'), findsNothing);
    await host.fail(tester, 'still not');
    expectOnly(_error);
    expect(errorText(tester), 'Bad state: still not');

    await _press(tester);
    expectOnly(_loading);
    await host.answer(tester, _first);
    expectOnly(_tree);
    expect(host.sinces, <String?>[null, null, null]);
  });

  testWidgets('a controller that is passed drives the panel and outlives it', (
    tester,
  ) async {
    final ObservationPanelController controller = ObservationPanelController(
      loader: host.load,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ObservationPanel(
            loader: ({String? since}) => throw StateError('not this one'),
            controller: controller,
          ),
        ),
      ),
    );
    await _settle(tester);
    expect(host.sinces, <String?>[null]);
    await host.answer(tester, _first);
    expect(find.byKey(_tree), findsOneWidget);
    expect(controller.value.revision, 'k-1');

    await tester.pumpWidget(const SizedBox.shrink());

    // A disposed notifier refuses a listener.
    void listener() {}
    controller.addListener(listener);
    controller.removeListener(listener);
  });
}
