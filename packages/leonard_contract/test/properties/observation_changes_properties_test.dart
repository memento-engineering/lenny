import 'dart:convert';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:glados/glados.dart';
import 'package:leonard_contract/leonard_contract.dart';

import '../support/json_patch.dart';

/// Two of the names have a character that a path escapes.
const List<String> _namespaces = <String>['a', 'b/c', 'd~e'];

/// What one namespace shows in one round.
final Generator<Component> _state = any.combine4(
  any.intInRange(0, 10),
  // Below 0 the member or the item is absent.
  any.listWithLength(3, any.intInRange(-1, 3)),
  any.listWithLength(4, any.intInRange(-1, 3)),
  // The items stand in the order of these.
  any.listWithLength(4, any.intInRange(0, 100)),
  (int kind, List<int> members, List<int> items, List<int> ranks) =>
      switch (kind) {
        0 => const Fragment(),
        1 => _Throws('fault ${members.first}'),
        2 => Field('top', members.first),
        _ => _node(members, items, ranks),
      },
);

final Generator<List<List<Component>>> _rounds = any.listWithLengthInRange(
  0,
  25,
  any.listWithLength(_namespaces.length, _state),
);

/// A group whose members and whose items each have a key, as those of an
/// extension that names what comes and goes.
Component _node(List<int> members, List<int> items, List<int> ranks) {
  final List<int> order = <int>[
    for (int id = 0; id < items.length; id++)
      if (items[id] >= 0) id,
  ]..sort((int one, int other) => ranks[one].compareTo(ranks[other]));
  return Node(
    'top',
    children: <Component>[
      for (final (int index, int value) in members.indexed)
        if (value >= 0) Field('m$index', value, key: ValueKey<int>(index)),
      Sequence(
        'items',
        children: <Component>[
          for (final int id in order)
            Node(
              'item',
              key: ValueKey<int>(id),
              children: <Component>[Field('id', id), Field('value', items[id])],
            ),
        ],
      ),
    ],
  );
}

void main() {
  final Map<String, int> seen = <String, int>{};

  // An empty generator, or one that never moves an item, cannot pass.
  tearDownAll(() {
    for (final String operation in <String>[
      'add',
      'remove',
      'replace',
      'move',
    ]) {
      expect(
        seen[operation] ?? 0,
        isPositive,
        reason: 'no $operation was seen',
      );
    }
  });

  Glados<List<List<Component>>>(_rounds).test(
    'the changes from every held revision give the newest document',
    (List<List<Component>> rounds) {
      final List<_Shown> shown = <_Shown>[
        for (int i = 0; i < _namespaces.length; i++) _Shown(),
      ];
      final ObservationTree tree = ObservationTree(
        sources: <String, Component Function()>{
          for (final (int index, String namespace) in _namespaces.indexed)
            namespace: () => _Shows(shown[index]),
        },
        log: (_) {},
      );
      try {
        // The document of each revision, in the order they were made.
        final Map<String, Object?> recorded = <String, Object?>{};
        for (final List<Component> round in rounds) {
          for (final (int index, Component state) in round.indexed) {
            shown[index].show(state);
          }

          // First, and with no `since`: a request that names the oldest
          // revision held would keep that one and drop the next.
          final ObservationReply whole = tree.observe();
          expect(whole.base, isNull);
          expect(whole.changes, isNull);
          final Object? newest = jsonDecode(jsonEncode(whole.document));
          expect(recorded[whole.revision] ?? newest, newest);
          recorded[whole.revision] = newest;

          for (final (int age, String revision)
              in recorded.keys.toList().indexed) {
            final ObservationReply reply = tree.observe(since: revision);
            expect(reply.revision, whole.revision);
            expect(reply.document, newest);
            if (age < recorded.length - 8) {
              expect(reply.base, isNull);
              expect(reply.changes, isNull);
              continue;
            }
            expect(reply.base, revision);
            expect(applyJsonPatch(recorded[revision], reply.changes!), newest);
            if (revision == whole.revision) expect(reply.changes, isEmpty);
            for (final Map<String, Object?> change in reply.changes!) {
              seen.update(
                change['op']! as String,
                (int count) => count + 1,
                ifAbsent: () => 1,
              );
            }
          }
        }
      } finally {
        tree.dispose();
      }
    },
  );
}

class _Shown extends StateNotifier<Component> {
  _Shown() : super(const Fragment());

  void show(Component next) => state = next;
}

/// Shows what [shown] holds, and stays mounted when that changes.
class _Shows extends StatelessComponent {
  const _Shows(this.shown);

  final _Shown shown;

  @override
  Component build(BuildContext context) =>
      StateNotifierProvider<_Shown, Component>.value(
        value: shown,
        child: const _Current(),
      );
}

class _Current extends StatelessComponent {
  const _Current();

  @override
  Component build(BuildContext context) => context.watch<Component>();
}

class _Throws extends StatelessComponent {
  const _Throws(this.message);

  final String message;

  @override
  Component build(BuildContext context) => throw StateError(message);
}
