import 'dart:collection';
import 'dart:convert';

import 'package:leonard_agent/src/observation/observation_cut.dart';
import 'package:test/test.dart';

/// The record-by-record cut that `encodeCoreWithBudget` first shipped with,
/// kept as the reference. It encodes the whole reply again after each record it
/// drops.
BudgetedJson _referenceCut(Map<String, Object?> fragment, int budget) {
  final String raw = jsonEncode(fragment);
  final int originalBytes = utf8.encode(raw).length;
  if (originalBytes <= budget) {
    return BudgetedJson(json: raw, bytes: originalBytes, truncated: false);
  }

  final Object? rawSemantics = fragment['semantics'];
  final List<Object?> semantics = rawSemantics is List
      ? List<Object?>.from(rawSemantics)
      : <Object?>[];
  final Set<Object?> layerNodes = <Object?>{
    for (final Object? l
        in fragment['route_layers'] as List<Object?>? ?? const <Object?>[])
      if (l is Map) l['node'],
  };
  int droppedNodes = 0;
  final Map<String, Object?> degraded = <String, Object?>{
    ...fragment,
    'semantics': semantics,
    '_truncated': true,
    'originalBytes': originalBytes,
    'budgetBytes': budget,
    'droppedNodes': droppedNodes,
  };
  String encoded = jsonEncode(degraded);
  while (utf8.encode(encoded).length > budget) {
    final int drop = semantics.lastIndexWhere(
      (Object? r) => !(r is Map && layerNodes.contains(r['id'])),
    );
    if (drop < 0) break;
    semantics.removeAt(drop);
    droppedNodes++;
    degraded['droppedNodes'] = droppedNodes;
    encoded = jsonEncode(degraded);
  }
  return BudgetedJson(
    json: encoded,
    bytes: utf8.encode(encoded).length,
    truncated: true,
  );
}

/// Expects `encodeCoreWithBudget` to return what [_referenceCut] returns, and
/// returns that.
BudgetedJson _expectSameCut(Map<String, Object?> fragment, int budget) {
  final BudgetedJson expected = _referenceCut(fragment, budget);
  final BudgetedJson actual = encodeCoreWithBudget(fragment, budget);
  expect(actual.json, expected.json, reason: 'json at budget $budget');
  expect(actual.bytes, expected.bytes, reason: 'bytes at budget $budget');
  expect(
    actual.truncated,
    expected.truncated,
    reason: 'truncated at budget $budget',
  );
  return expected;
}

Map<String, Object?> _coreFragment(
  List<Object?> records, {
  List<Object?>? routeLayers,
}) => <String, Object?>{
  'semantics': records,
  'routes': <String>['/panel'],
  'route_layers': ?routeLayers,
  'errors': <Object?>[],
  'stability': <String, Object?>{'policy': 'action-relative'},
};

/// [count] records whose labels repeat [unit] a number of times that varies.
List<Object?> _records(int count, String unit) => <Object?>[
  for (int i = 0; i < count; i++)
    <String, Object?>{'id': i, 'label': unit * (1 + i * 7 % 13)},
];

/// Two-, three- and four-byte characters, a quote and a newline.
const String _multiByteLabel = 'é€😀"\n';

int _encodedBytes(Map<String, Object?> fragment) =>
    utf8.encode(jsonEncode(fragment)).length;

Map<String, Object?> _decode(BudgetedJson out) =>
    jsonDecode(out.json) as Map<String, Object?>;

/// A record that counts its reads: each pass over its entries and each lookup.
class _CountingRecord extends MapBase<String, Object?> {
  _CountingRecord(this.inner);

  final Map<String, Object?> inner;
  int reads = 0;

  @override
  Object? operator [](Object? key) {
    reads++;
    return inner[key];
  }

  @override
  Iterable<String> get keys {
    reads++;
    return inner.keys;
  }

  @override
  void forEach(void Function(String key, Object? value) action) {
    reads++;
    inner.forEach(action);
  }

  @override
  int get length => inner.length;

  @override
  bool get isEmpty => inner.isEmpty;

  @override
  void operator []=(String key, Object? value) =>
      throw UnsupportedError('read-only');

  @override
  void clear() => throw UnsupportedError('read-only');

  @override
  Object? remove(Object? key) => throw UnsupportedError('read-only');
}

void main() {
  group('encodeCoreWithBudget', () {
    test('defaults the core budget to 32768 bytes', () {
      expect(kCoreBudgetBytes, 32768);
    });

    test('under-budget core round-trips verbatim', () {
      final Map<String, Object?> fragment = <String, Object?>{
        'semantics': <Object?>[],
        'routes': <String>['/panel'],
        'errors': <Object?>[],
        'stability': <String, Object?>{'policy': 'action-relative'},
      };

      final BudgetedJson out = encodeCoreWithBudget(fragment, 4096);

      expect(out.truncated, isFalse);
      expect(jsonDecode(out.json), fragment);
      expect(out.bytes, utf8.encode(out.json).length);
    });

    test('oversized core drops the semantics tail and preserves metadata', () {
      final Map<String, Object?> fragment = <String, Object?>{
        'semantics': <Object?>[
          <String, Object?>{'id': 1, 'label': 'root'},
          <String, Object?>{'id': 2, 'label': 'child-${'x' * 80}'},
          <String, Object?>{'id': 3, 'label': 'deep-child-${'y' * 80}'},
        ],
        'routes': <String>['/panel'],
        'errors': <Object?>[],
        'stability': <String, Object?>{'policy': 'action-relative'},
      };
      final int originalBytes = utf8.encode(jsonEncode(fragment)).length;
      final Map<String, Object?> oneNode = <String, Object?>{
        ...fragment,
        'semantics': <Object?>[
          <String, Object?>{'id': 1, 'label': 'root'},
        ],
        '_truncated': true,
        'originalBytes': originalBytes,
        'budgetBytes': 0,
        'droppedNodes': 2,
      };
      int budget = utf8.encode(jsonEncode(oneNode)).length;
      oneNode['budgetBytes'] = budget;
      budget = utf8.encode(jsonEncode(oneNode)).length;

      final BudgetedJson out = encodeCoreWithBudget(fragment, budget);
      final Map<String, Object?> decoded =
          jsonDecode(out.json) as Map<String, Object?>;

      expect(out.truncated, isTrue);
      expect(out.bytes, lessThanOrEqualTo(budget));
      expect(decoded['semantics'], <Object?>[
        <String, Object?>{'id': 1, 'label': 'root'},
      ]);
      expect(decoded['routes'], <String>['/panel']);
      expect(decoded['errors'], <Object?>[]);
      expect(decoded['stability'], isNotNull);
      expect(decoded['_truncated'], isTrue);
      expect(decoded['originalBytes'], originalBytes);
      expect(decoded['budgetBytes'], budget);
      expect(decoded['droppedNodes'], 2);
    });

    test('trimming keeps route_layers and each layer node record', () {
      final Map<String, Object?> fragment = <String, Object?>{
        'semantics': <Object?>[
          <String, Object?>{'id': 1, 'label': 'page ' * 20},
          <String, Object?>{'id': 2},
          <String, Object?>{'id': 3, 'label': 'dialog body ' * 20},
        ],
        'routes': <String>[],
        'route_layers': <Object?>[
          <String, Object?>{'node': 2, 'name': 'Alert'},
        ],
        'errors': <Object?>[],
        'stability': <String, Object?>{'policy': 'action-relative'},
      };

      final BudgetedJson out = encodeCoreWithBudget(fragment, 1);
      final Map<String, Object?> decoded =
          jsonDecode(out.json) as Map<String, Object?>;

      expect(out.truncated, isTrue);
      expect(decoded['semantics'], <Object?>[
        <String, Object?>{'id': 2},
      ]);
      expect(decoded['route_layers'], fragment['route_layers']);
      expect(decoded['droppedNodes'], 2);
    });

    test('tiny budget retains mandatory metadata after dropping all nodes', () {
      final Map<String, Object?> fragment = <String, Object?>{
        'semantics': <Object?>[
          <String, Object?>{'id': 1},
          <String, Object?>{'id': 2},
        ],
        'routes': <String>['/panel'],
        'errors': <Object?>[],
        'stability': <String, Object?>{'policy': 'action-relative'},
      };

      final BudgetedJson out = encodeCoreWithBudget(fragment, 1);
      final Map<String, Object?> decoded =
          jsonDecode(out.json) as Map<String, Object?>;

      expect(out.truncated, isTrue);
      expect(out.bytes, greaterThan(1));
      expect(decoded['semantics'], isEmpty);
      expect(decoded['routes'], <String>['/panel']);
      expect(decoded['errors'], <Object?>[]);
      expect(decoded['stability'], isNotNull);
      expect(decoded['droppedNodes'], 2);
    });

    test('a cut equals the record-by-record cut for every size, label and '
        'budget', () {
      for (final String label in <String>['x', _multiByteLabel]) {
        for (final int count in <int>[0, 1, 40, 400]) {
          final Map<String, Object?> fragment = _coreFragment(
            _records(count, label),
          );
          final int o = _encodedBytes(fragment);
          final Set<String> seen = <String>{};
          for (final int budget in <int>[
            0,
            1,
            o ~/ 4,
            o ~/ 2,
            o * 3 ~/ 4,
            o - 1,
            o,
            o + 1,
          ]) {
            final Map<String, Object?> decoded = _decode(
              _expectSameCut(fragment, budget),
            );
            final int kept = (decoded['semantics']! as List<Object?>).length;
            seen.add(switch (kept) {
              0 => 'none',
              _ when kept == count => 'all',
              _ => 'some',
            });
          }
          if (count >= 40) {
            expect(
              seen,
              containsAll(<String>['none', 'some', 'all']),
              reason: '$count records',
            );
          }
        }
      }
    });

    test('a cut equals the record-by-record cut at its exact size and one '
        'byte below', () {
      final Map<String, Object?> fragment = _coreFragment(
        _records(40, _multiByteLabel),
      );
      final int o = _encodedBytes(fragment);
      for (final int budget in <int>[o ~/ 4, o ~/ 2, o * 3 ~/ 4]) {
        final int exact = _referenceCut(fragment, budget).bytes;
        _expectSameCut(fragment, exact);
        _expectSameCut(fragment, exact - 1);
      }
    });

    test('a cut equals the record-by-record cut as droppedNodes gains a '
        'digit', () {
      final Map<String, Object?> fragment = _coreFragment(<Object?>[
        for (int i = 0; i < 120; i++) <String, Object?>{'id': i},
      ]);
      final int o = _encodedBytes(fragment);
      final Set<Object?> dropped = <Object?>{
        for (int budget = 0; budget <= o + 1; budget++)
          _decode(_expectSameCut(fragment, budget))['droppedNodes'],
      };
      expect(dropped, containsAll(<int>[9, 10, 99, 100]));
    });

    test('a layer record at the tail is kept, also over the budget', () {
      final Map<String, Object?> fragment = _coreFragment(
        _records(40, 'x'),
        routeLayers: <Object?>[
          <String, Object?>{'node': 20, 'name': 'Home'},
          <String, Object?>{'node': 39, 'name': null},
        ],
      );
      final int o = _encodedBytes(fragment);
      for (int budget = 0; budget <= o + 1; budget++) {
        _expectSameCut(fragment, budget);
      }

      final BudgetedJson out = encodeCoreWithBudget(fragment, 1);
      final Map<String, Object?> decoded = _decode(out);
      final List<Object?> keptIds = <Object?>[
        for (final Object? r in decoded['semantics']! as List<Object?>)
          (r! as Map<String, Object?>)['id'],
      ];
      expect(keptIds, <int>[20, 39]);
      expect(decoded['droppedNodes'], 38);
      expect(out.bytes, greaterThan(1));
    });

    test('a fragment whose semantics is no list is cut as before', () {
      final Map<String, Object?> fragment = _coreFragment(<Object?>[]);
      for (final Map<String, Object?> f in <Map<String, Object?>>[
        <String, Object?>{...fragment}..remove('semantics'),
        <String, Object?>{...fragment, 'semantics': null},
        <String, Object?>{...fragment, 'semantics': 'none'},
      ]) {
        final BudgetedJson out = _expectSameCut(f, 0);
        expect(out.truncated, isTrue);
        expect(_decode(out)['semantics'], isEmpty);
      }
    });

    test('a cut reads each record at most three times', () {
      final List<_CountingRecord> records = <_CountingRecord>[
        for (int i = 0; i < 400; i++)
          _CountingRecord(<String, Object?>{'id': i, 'label': 'x' * 80}),
      ];

      final BudgetedJson out = encodeCoreWithBudget(
        _coreFragment(records),
        8192,
      );

      final Map<String, Object?> decoded = _decode(out);
      expect(out.truncated, isTrue);
      expect(decoded['semantics'], isNotEmpty);
      expect(decoded['droppedNodes'], greaterThan(0));
      for (final _CountingRecord r in records) {
        expect(r.reads, lessThanOrEqualTo(3), reason: 'record ${r.inner}');
      }
    });
  });

  group('encodeWithBudget passthrough', () {
    test('fragment under budget round-trips verbatim', () {
      final BudgetedJson out = encodeWithBudget(<String, Object?>{
        'a': 1,
        'b': 'hi',
      }, 1024);
      expect(out.truncated, isFalse);
      expect(jsonDecode(out.json), <String, Object?>{'a': 1, 'b': 'hi'});
      expect(out.bytes, utf8.encode(out.json).length);
    });

    test('fragment exactly at budget is kept', () {
      final String raw = jsonEncode(<String, Object?>{'k': 'v'});
      final int budget = utf8.encode(raw).length;
      final BudgetedJson out = encodeWithBudget(<String, Object?>{
        'k': 'v',
      }, budget);
      expect(out.truncated, isFalse);
      expect(out.json, raw);
    });
  });

  group('encodeWithBudget truncation marker', () {
    test('overflow yields PRD §11.4 marker shape', () {
      final Map<String, Object?> big = <String, Object?>{
        'payload': List<int>.filled(500, 9),
      };
      final int original = utf8.encode(jsonEncode(big)).length;
      final BudgetedJson out = encodeWithBudget(big, 32);
      expect(out.truncated, isTrue);
      final Map<String, Object?> decoded =
          jsonDecode(out.json) as Map<String, Object?>;
      expect(decoded['_truncated'], isTrue);
      expect(decoded['originalBytes'], original);
      expect(decoded['budgetBytes'], 32);
    });
  });

  group('distributeExtensionBudgets', () {
    test('defaults to 1024 per extension when not requested', () {
      final Map<String, int> eff = distributeExtensionBudgets(
        const <String, int>{},
        <String>['a', 'b'],
      );
      expect(eff['a'], 1024);
      expect(eff['b'], 1024);
      // Sum exactly hits the cap (2048), so no scaling occurs.
      final int sum = eff.values.fold<int>(0, (int x, int y) => x + y);
      expect(sum, 2048);
    });

    test('explicit overrides preserved when sum <= cap', () {
      final Map<String, int> eff = distributeExtensionBudgets(
        const <String, int>{'a': 256, 'b': 512},
        <String>['a', 'b'],
      );
      expect(eff['a'], 256);
      expect(eff['b'], 512);
    });

    test('sum > 2048 scales proportionally', () {
      // 1500 + 1500 + 1500 = 4500. scale = 2048 / 4500 ≈ 0.4551.
      // floor(1500 * scale) = 682.
      final Map<String, int> eff = distributeExtensionBudgets(
        const <String, int>{'a': 1500, 'b': 1500, 'c': 1500},
        <String>['a', 'b', 'c'],
      );
      expect(eff['a'], 682);
      expect(eff['b'], 682);
      expect(eff['c'], 682);
      expect(
        eff.values.fold<int>(0, (int x, int y) => x + y),
        lessThanOrEqualTo(2048),
      );
    });

    test('mix of requested + default still respects cap', () {
      // explicit 'a':2000, 'b' defaults to 1024 -> sum 3024 > 2048.
      final Map<String, int> eff = distributeExtensionBudgets(
        const <String, int>{'a': 2000},
        <String>['a', 'b'],
      );
      expect(
        eff.values.fold<int>(0, (int x, int y) => x + y),
        lessThanOrEqualTo(2048),
      );
    });
  });

  group('cutObservation of a document', () {
    /// A fragment that encodes to exactly [bytes] bytes.
    Map<String, dynamic> fragmentOf(int bytes) => <String, dynamic>{
      'v': 'x' * (bytes - '{"v":""}'.length),
    };

    /// The reply for the screen that [flat] holds as one map: its `stability`
    /// and screenshot stand beside the document, the rest is the core, and
    /// [others] are the other fragments.
    Map<String, dynamic> replyOf(
      Map<String, Object?> flat, [
      Map<String, Object?> others = const <String, Object?>{},
    ]) {
      const Set<String> beside = <String>{'stability', 'screenshot_png_b64'};
      return <String, dynamic>{
        'document': <String, dynamic>{
          'core': <String, dynamic>{
            for (final MapEntry<String, Object?> e in flat.entries)
              if (!beside.contains(e.key)) e.key: e.value,
          },
          ...others,
        },
        for (final MapEntry<String, Object?> e in flat.entries)
          if (beside.contains(e.key)) e.key: e.value,
      };
    }

    Map<String, dynamic> documentOf(Map<String, dynamic> reply) =>
        reply['document'] as Map<String, dynamic>;

    Map<String, dynamic> coreOf(Map<String, dynamic> reply) =>
        documentOf(reply)['core'] as Map<String, dynamic>;

    test('leaves its input unchanged', () {
      final Map<String, dynamic> value = replyOf(
        _coreFragment(
          _records(1000, 'x' * 10),
          routeLayers: <Object?>[
            <String, Object?>{'node': 999, 'name': 'Home'},
          ],
        ),
        <String, Object?>{'big': fragmentOf(4000)},
      );
      final String before = jsonEncode(value);

      final Map<String, dynamic> cut = cutObservation(
        value,
        namespaces: <String>['core', 'big'],
      );

      expect(coreOf(cut)['_truncated'], isTrue);
      expect(coreOf(cut)['budgetBytes'], kCoreBudgetBytes);
      expect(coreOf(cut)['droppedNodes'], greaterThan(0));
      expect(documentOf(cut)['big'], <String, dynamic>{
        '_truncated': true,
        'originalBytes': 4000,
        'budgetBytes': 1024,
      });
      expect(jsonEncode(value), before);
    });

    test('keeps the order of the members', () {
      final Map<String, dynamic> value = <String, dynamic>{
        'document': <String, dynamic>{
          'b': fragmentOf(4000),
          'core': <String, dynamic>{'semantics': _records(1000, 'x' * 10)},
          'a': fragmentOf(10),
        },
        'stability': <String, dynamic>{'policy': 'action-relative'},
        'screenshot_png_b64': 'AAAA',
      };

      final Map<String, dynamic> cut = cutObservation(
        value,
        namespaces: <String>['core', 'a', 'b'],
      );

      expect(cut.keys, <String>['document', 'stability', 'screenshot_png_b64']);
      expect(documentOf(cut).keys, <String>['b', 'core', 'a']);
      expect(cut['stability'], value['stability']);
      expect(cut['screenshot_png_b64'], 'AAAA');
    });

    test('an unlisted extension gets the 1,024-byte default', () {
      final Map<String, dynamic> value =
          replyOf(_coreFragment(<Object?>[]), <String, Object?>{
            'a': fragmentOf(900),
            'unlisted': fragmentOf(900),
            'unlisted_big': fragmentOf(1100),
          });

      final Map<String, dynamic> cut = cutObservation(
        value,
        namespaces: <String>['core', 'a', 'b', 'c'],
      );

      expect(documentOf(cut), <String, dynamic>{
        'core': coreOf(value),
        'a': <String, dynamic>{
          '_truncated': true,
          'originalBytes': 900,
          'budgetBytes': 512,
        },
        'unlisted': fragmentOf(900),
        'unlisted_big': <String, dynamic>{
          '_truncated': true,
          'originalBytes': 1100,
          'budgetBytes': 1024,
        },
      });
    });

    test('a document with no core is returned as it is', () {
      final Map<String, dynamic> value = <String, dynamic>{
        'document': <String, dynamic>{'tmux': fragmentOf(100000)},
      };

      expect(
        cutObservation(value, namespaces: <String>['tmux'], coreBudgetBytes: 1),
        same(value),
      );
    });

    test('a core with no semantics list is returned as it is', () {
      for (final Object? core in <Object?>[
        null,
        'none',
        <String, dynamic>{'v': 'x' * 100},
        <String, dynamic>{'semantics': 'none'},
      ]) {
        final Map<String, dynamic> value = <String, dynamic>{
          'document': <String, dynamic>{'core': core, 'a': fragmentOf(4000)},
        };
        expect(
          cutObservation(
            value,
            namespaces: <String>['core', 'a'],
            coreBudgetBytes: 1,
          ),
          same(value),
          reason: 'core: $core',
        );
      }
    });

    test('a fragment that is no map is passed on beside one that is cut', () {
      final String text = 'x' * 4000;
      final Map<String, dynamic> value = replyOf(
        _coreFragment(<Object?>[]),
        <String, Object?>{'text': text, 'big': fragmentOf(4000)},
      );

      final Map<String, dynamic> cut = cutObservation(
        value,
        namespaces: <String>['text', 'big'],
      );

      expect(documentOf(cut), <String, dynamic>{
        'core': coreOf(value),
        'text': text,
        'big': <String, dynamic>{
          '_truncated': true,
          'originalBytes': 4000,
          'budgetBytes': 1024,
        },
      });
    });

    test('a document that is no map is returned as it is', () {
      final Map<String, dynamic> value = <String, dynamic>{
        'document': <Object?>['not', 'a', 'map'],
        'stability': <String, dynamic>{'policy': 'x' * 100000},
      };

      expect(cutObservation(value, namespaces: <String>['core']), same(value));
    });

    test('a route_layers member that is no list does not fail the cut', () {
      final Map<String, dynamic> value = replyOf(<String, Object?>{
        ..._coreFragment(_records(1000, 'x' * 10)),
        'route_layers': 'not a list',
      });

      final Map<String, dynamic> cut = cutObservation(
        value,
        namespaces: <String>['core'],
      );

      expect(coreOf(cut)['_truncated'], isTrue);
      expect(coreOf(cut)['droppedNodes'], greaterThan(0));
      expect(coreOf(cut)['route_layers'], 'not a list');
    });

    test('a document over the core budget keeps the nodes the flat reply '
        'kept', () {
      final Map<String, Object?> flat = <String, Object?>{
        ..._coreFragment(
          _records(600, _multiByteLabel),
          routeLayers: <Object?>[
            <String, Object?>{'node': 0, 'name': 'Home'},
            <String, Object?>{'node': 599, 'name': 'Alert'},
          ],
        ),
        'screenshot_png_b64': 'A' * 8000,
      };
      final BudgetedJson atDefault = _referenceCut(flat, kCoreBudgetBytes);
      expect(atDefault.truncated, isTrue);

      for (final int? budget in <int?>[
        null,
        atDefault.bytes,
        atDefault.bytes - 1,
      ]) {
        final Map<String, Object?> expected = _decode(
          _referenceCut(flat, budget ?? kCoreBudgetBytes),
        );

        final Map<String, dynamic> cut = cutObservation(
          replyOf(flat),
          namespaces: <String>['core'],
          coreBudgetBytes: budget,
        );

        final Map<String, dynamic> core = coreOf(cut);
        final String reason = 'at budget $budget';
        expect(core['semantics'], expected['semantics'], reason: reason);
        expect(core['droppedNodes'], expected['droppedNodes'], reason: reason);
        expect(
          core['originalBytes'],
          expected['originalBytes'],
          reason: reason,
        );
        // Nothing else differs either: only where the members stand.
        expect(cut, replyOf(expected), reason: reason);
      }

      // The screenshot is what the budget is short of: without it the same
      // screen keeps more nodes.
      int kept(Map<String, Object?> screen) =>
          (coreOf(
                    cutObservation(
                      replyOf(screen),
                      namespaces: <String>['core'],
                    ),
                  )['semantics']
                  as List<Object?>)
              .length;
      expect(
        kept(<String, Object?>{...flat}..remove('screenshot_png_b64')),
        greaterThan(kept(flat)),
      );
    });
  });
}
