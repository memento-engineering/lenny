// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leonard_devtools/src/observation/observation_tree_view.dart';

const String _nodeKey = 'observation.node.';

Future<void> _show(WidgetTester tester, Map<String, Object?> document) => tester
    .pumpWidget(MaterialApp(home: ObservationTreeView(document: document)));

Finder _row(String path) => find.byKey(Key('$_nodeKey$path'));

Finder _in(String path, Finder what) =>
    find.descendant(of: _row(path), matching: what);

Future<void> _toggle(WidgetTester tester, String path) async {
  await tester.tap(find.byKey(Key('observation.toggle.$path')));
  await tester.pump();
}

Future<void> _select(WidgetTester tester, String path) async {
  await tester.tap(_row(path));
  await tester.pump();
}

/// The path of each row on screen, from top to bottom.
List<String> _rows(WidgetTester tester) {
  final List<Element> rows = find
      .byWidgetPredicate(
        (Widget widget) => switch (widget.key) {
          ValueKey<String>(:final String value) => value.startsWith(_nodeKey),
          _ => false,
        },
      )
      .evaluate()
      .toList();
  double top(Element row) =>
      (row.renderObject! as RenderBox).localToGlobal(Offset.zero).dy;
  rows.sort((Element a, Element b) => top(a).compareTo(top(b)));
  return <String>[
    for (final Element row in rows)
      (row.widget.key! as ValueKey<String>).value.substring(_nodeKey.length),
  ];
}

/// What the details show as [name]: the path or the value.
String? _detail(WidgetTester tester, String name) => tester
    .widget<SelectableText>(find.byKey(Key('observation.details.$name')))
    .data;

void _expectNothingSelected() {
  expect(find.byKey(const Key('observation.details.empty')), findsOneWidget);
  expect(find.byKey(const Key('observation.details.path')), findsNothing);
}

const Map<String, Object?> _failure = <String, Object?>{
  'message': 'Bad state: boom',
  'context': 'building Items',
};

void main() {
  testWidgets('shows the namespaces under an open root and nothing selected', (
    tester,
  ) async {
    await _show(tester, const <String, Object?>{
      'core': <String, Object?>{'errors': <Object?>[]},
      'a': <String, Object?>{},
    });

    expect(_rows(tester), <String>['', '/core', '/a']);
    expect(_in('', find.text('document')), findsOneWidget);
    expect(_in('', find.text('2 members')), findsOneWidget);
    expect(_in('/core', find.text('1 member')), findsOneWidget);
    expect(_in('/a', find.text('0 members')), findsOneWidget);
    _expectNothingSelected();
  });

  testWidgets('shows members and items in order and closes a branch', (
    tester,
  ) async {
    await _show(tester, const <String, Object?>{
      'ns': <String, Object?>{
        'z': 1,
        'a': <Object?>['first', 'second'],
        'm': 2,
      },
    });

    await _toggle(tester, '/ns');
    expect(_rows(tester), <String>['', '/ns', '/ns/z', '/ns/a', '/ns/m']);
    expect(_in('/ns/a', find.text('2 items')), findsOneWidget);

    await _toggle(tester, '/ns/a');
    expect(_rows(tester), <String>[
      '',
      '/ns',
      '/ns/z',
      '/ns/a',
      '/ns/a/0',
      '/ns/a/1',
      '/ns/m',
    ]);
    expect(_in('/ns/a/1', find.text('1')), findsOneWidget);
    expect(_in('/ns/a/1', find.text('"second"')), findsOneWidget);

    await _toggle(tester, '/ns');
    expect(_rows(tester), <String>['', '/ns']);
  });

  testWidgets('shows the value of each kind of leaf, so that they differ', (
    tester,
  ) async {
    await _show(tester, const <String, Object?>{
      'ns': <String, Object?>{
        'text': '1',
        'number': 1,
        'none': null,
        'flag': true,
        'lines': 'one\ntwo',
      },
    });
    await _toggle(tester, '/ns');

    expect(_in('/ns/text', find.text('"1"')), findsOneWidget);
    expect(_in('/ns/number', find.text('1')), findsOneWidget);
    expect(_in('/ns/none', find.text('null')), findsOneWidget);
    expect(_in('/ns/flag', find.text('true')), findsOneWidget);
    expect(_in('/ns/lines', find.text(r'"one\ntwo"')), findsOneWidget);
    // A leaf has nothing to open.
    expect(find.byKey(const Key('observation.toggle./ns/text')), findsNothing);

    await _select(tester, '/ns/lines');
    expect(_detail(tester, 'path'), '/ns/lines');
    expect(_detail(tester, 'value'), 'one\ntwo');
    await _select(tester, '/ns/none');
    expect(_detail(tester, 'value'), 'null');
    await _select(tester, '/ns');
    expect(_detail(tester, 'path'), '/ns');
    expect(_detail(tester, 'value'), '5 members');
  });

  testWidgets('a name with a slash and a tilde has a path of its own', (
    tester,
  ) async {
    await _show(tester, const <String, Object?>{
      'ns': <String, Object?>{
        '/items~': <String, Object?>{'count': 3},
      },
    });
    await _toggle(tester, '/ns');
    await _toggle(tester, '/ns/~1items~0');
    await _select(tester, '/ns/~1items~0/count');

    expect(_in('/ns/~1items~0', find.text('/items~')), findsOneWidget);
    expect(_detail(tester, 'path'), '/ns/~1items~0/count');
    expect(_detail(tester, 'value'), '3');
  });

  group('when the document is replaced', () {
    Map<String, Object?> items(List<Object?> items) => <String, Object?>{
      'ns': <String, Object?>{'items': items},
    };

    testWidgets('the item that took the place of the selected one is '
        'selected', (tester) async {
      await _show(tester, items(<Object?>['a', 'b', 'c']));
      await _toggle(tester, '/ns');
      await _toggle(tester, '/ns/items');
      await _select(tester, '/ns/items/1');
      expect(_detail(tester, 'value'), 'b');

      await _show(tester, items(<Object?>['a', 'c']));

      expect(_detail(tester, 'path'), '/ns/items/1');
      expect(_detail(tester, 'value'), 'c');
      expect(
        tester
            .widget<ListTile>(_in('/ns/items/1', find.byType(ListTile)))
            .selected,
        isTrue,
      );
    });

    testWidgets('nothing is selected when the selected item was the last', (
      tester,
    ) async {
      await _show(tester, items(<Object?>['a', 'b']));
      await _toggle(tester, '/ns');
      await _toggle(tester, '/ns/items');
      await _select(tester, '/ns/items/1');

      await _show(tester, items(<Object?>['a']));

      _expectNothingSelected();
      expect(_rows(tester), <String>['', '/ns', '/ns/items', '/ns/items/0']);
    });

    testWidgets('nothing is selected when the selected member left, also when '
        'it comes back', (tester) async {
      const Map<String, Object?> both = <String, Object?>{
        'ns': <String, Object?>{'gone': 1, 'stays': 2},
      };
      await _show(tester, both);
      await _toggle(tester, '/ns');
      await _select(tester, '/ns/gone');
      expect(_detail(tester, 'value'), '1');

      await _show(tester, const <String, Object?>{
        'ns': <String, Object?>{'stays': 2},
      });
      _expectNothingSelected();

      await _show(tester, both);
      _expectNothingSelected();
    });

    testWidgets('an open branch that left and came back is closed', (
      tester,
    ) async {
      const Map<String, Object?> both = <String, Object?>{
        'a': <String, Object?>{'x': 1},
        'b': <String, Object?>{'y': 2},
      };
      await _show(tester, both);
      await _toggle(tester, '/a');
      await _toggle(tester, '/b');
      expect(_rows(tester), <String>['', '/a', '/a/x', '/b', '/b/y']);

      await _show(tester, const <String, Object?>{
        'b': <String, Object?>{'y': 2},
      });
      expect(_rows(tester), <String>['', '/b', '/b/y']);

      await _show(tester, both);
      expect(_rows(tester), <String>['', '/a', '/b', '/b/y']);
    });
  });

  group('an error', () {
    void expectError(WidgetTester tester, String path) {
      final Finder icon = _in(path, find.byIcon(Icons.error_outline));
      expect(icon, findsOneWidget, reason: path);
      expect(
        tester.widget<Icon>(icon).color,
        Theme.of(tester.element(icon)).colorScheme.error,
      );
      expect(_in(path, find.textContaining('Bad state: boom')), findsOneWidget);
      expect(_in(path, find.textContaining('building Items')), findsOneWidget);
    }

    testWidgets('of a whole namespace shows on its row and on its member', (
      tester,
    ) async {
      await _show(tester, const <String, Object?>{
        'router': <String, Object?>{'error': _failure},
        'healthy': <String, Object?>{'ok': true},
      });
      expectError(tester, '/router');
      expect(find.byIcon(Icons.error_outline), findsOneWidget);

      await _toggle(tester, '/router');
      expectError(tester, '/router/error');

      await _select(tester, '/router/error');
      expect(_detail(tester, 'value'), 'Bad state: boom\nbuilding Items');

      // It opens as any other branch does.
      await _toggle(tester, '/router/error');
      expect(
        _in('/router/error/context', find.text('"building Items"')),
        findsOneWidget,
      );
    });

    testWidgets('of one part shows as a member error-1 beside the others', (
      tester,
    ) async {
      await _show(tester, const <String, Object?>{
        'ns': <String, Object?>{'count': 3, 'error-1': _failure},
      });
      expect(find.byIcon(Icons.error_outline), findsNothing);

      await _toggle(tester, '/ns');

      expectError(tester, '/ns/error-1');
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      await _select(tester, '/ns/error-1');
      expect(_detail(tester, 'value'), 'Bad state: boom\nbuilding Items');
    });

    testWidgets('is data when it has no message and no context', (
      tester,
    ) async {
      await _show(tester, const <String, Object?>{
        'ns': <String, Object?>{'error': 'none so far'},
      });
      await _toggle(tester, '/ns');

      expect(find.byIcon(Icons.error_outline), findsNothing);
      expect(_in('/ns/error', find.text('"none so far"')), findsOneWidget);
    });
  });
}
