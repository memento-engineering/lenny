import 'dart:async';
import 'dart:convert';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:leonard_contract/leonard_contract.dart';
import 'package:test/test.dart';

import '../support/json_patch.dart';

void main() {
  group('a kept tree', () {
    _test(
      'ten reads mount once and build only what watches the clock',
      () async {
        final _Counts watching = _Counts();
        final _Counts still = _Counts();
        int calls = 0;
        final _Host host = _Host(<String, Component Function()>{
          'watching': () {
            calls++;
            return _Probe(watching, watchesClock: true);
          },
          'still': () => _Probe(still),
        });

        for (int number = 1; number <= 10; number++) {
          expect(host.read(), <String, Object?>{
            'watching': <String, Object?>{'observation': number},
            'still': <String, Object?>{'observation': null},
          });
        }

        expect(calls, 1);
        // One at the mount and one for each read.
        expect(watching.builds, 11);
        expect(watching.inits, 1);
        expect(watching.disposals, 0);
        expect(still.builds, 1);
        expect(still.inits, 1);
        expect(still.disposals, 0);
        expect(host.log, isEmpty);
      },
    );

    _test(
      'an empty Fragment leaves its namespace out and keeps its State',
      () async {
        final _Counts counts = _Counts();
        final _Value<int?> value = _Value<int?>(null);
        final _Host host = _Host(<String, Component Function()>{
          'a': () => _Shows(value, (int? value) {
            return value == null
                ? const Fragment()
                : Node('a', children: <Component>[Field('value', value)]);
          }, counts: counts),
          'b': () => _good,
        });

        expect(host.read(), <String, Object?>{'b': _goodFragment});
        value.set(1);
        expect(host.read(), <String, Object?>{
          'a': <String, Object?>{'value': 1},
          'b': _goodFragment,
        });
        value.set(null);
        expect(host.read(), <String, Object?>{'b': _goodFragment});
        value.set(2);
        expect(host.read()['a'], <String, Object?>{'value': 2});

        expect(counts.inits, 1);
        expect(counts.disposals, 0);
        expect(host.log, isEmpty);
      },
    );

    _test(
      'a change builds nothing before the next read, which builds it once',
      () async {
        int builds = 0;
        final _Value<int> value = _Value<int>(1);
        final _Host host = _Host(<String, Component Function()>{
          'a': () => _Shows(value, (int value) {
            builds++;
            return _count(value);
          }),
        });
        expect(host.read()['a'], <String, Object?>{'count': 1});
        expect(builds, 1);

        value.set(2);
        await pumpEventQueue();
        expect(builds, 1);

        expect(host.read()['a'], <String, Object?>{'count': 2});
        expect(builds, 2);
        expect(host.log, isEmpty);
      },
    );

    _test(
      'ten changes between two reads build once, at the second read',
      () async {
        int builds = 0;
        final _Value<int> value = _Value<int>(1);
        final _Host host = _Host(<String, Component Function()>{
          'a': () => _Shows(value, (int value) {
            builds++;
            return _count(value);
          }),
        });
        host.read();

        for (int count = 2; count <= 11; count++) {
          value.set(count);
          // With frames enabled each would be built here.
          await pumpEventQueue();
        }
        expect(builds, 1);

        expect(host.read()['a'], <String, Object?>{'count': 11});
        expect(builds, 2);
      },
    );

    _test('a State that is disposed with the tree is disposed once', () async {
      final _Counts counts = _Counts();
      final _Host host = _Host(<String, Component Function()>{
        'a': () => _Probe(counts),
      });

      host.read();
      host.tree.dispose();
      host.tree.dispose();

      expect(counts.disposals, 1);
      expect(host.tree.read, throwsStateError);
      expect(host.tree.project('a'), isNull);
    });

    _test('the clock gives the number and the moment of each read', () async {
      final List<ObservationTime> times = <ObservationTime>[];
      int hour = 0;
      final ObservationTree tree = ObservationTree(
        sources: <String, Component Function()>{
          'a': () => _Builds((BuildContext context) {
            times.add(context.watch<ObservationTime>());
            return _good;
          }),
        },
        log: (_) {},
        now: () => DateTime.utc(2020, 1, 1, hour++),
      );
      addTearDown(tree.dispose);

      tree.read();
      tree.read();

      expect(times, <ObservationTime>[
        ObservationTime(number: 0, moment: DateTime.utc(2020)),
        ObservationTime(number: 1, moment: DateTime.utc(2020, 1, 1, 1)),
        ObservationTime(number: 2, moment: DateTime.utc(2020, 1, 1, 2)),
      ]);
    });

    _test('the reply of a read is the caller\'s to change', () async {
      final _Host host = _Host(<String, Component Function()>{
        'a': () => _good,
      });

      host.read()
        ..remove('a')
        ..['b'] = <String, Object?>{};

      expect(host.read(), <String, Object?>{'a': _goodFragment});
    });
  });

  group('a failure', () {
    _test(
      'a build that throws costs only its own namespace and reaches the log',
      () async {
        bool fails = false;
        final _Host host = _Host(<String, Component Function()>{
          'before': () => _good,
          'bad': () => _Builds((BuildContext context) {
            context.watch<ObservationTime>();
            return fails ? throw StateError('boom') : _good;
          }),
          'after': () => _good,
        });
        expect(host.read().keys, <String>['before', 'bad', 'after']);

        fails = true;
        final Map<String, Object?> read = host.read();
        expect(read, <String, Object?>{
          'before': _goodFragment,
          'bad': _error('Bad state: boom', 'building _Builds'),
          'after': _goodFragment,
        });
        expect(read.keys, <String>['before', 'bad', 'after']);
        expect(host.log.single, startsWith('perception of bad failed: '));
        expect(host.log.single, contains('boom'));
        // The trace of the build that threw, to find the line by.
        expect(host.log.single, contains('observation_tree_test.dart'));

        fails = false;
        expect(host.read().keys, <String>['before', 'bad', 'after']);
        expect(host.log, hasLength(1));
      },
    );

    _test('a build that throws at the top is read as one error that stays the '
        'same', () async {
      // Nothing marks the component: it reads this and watches nothing.
      bool fails = true;
      final _Host host = _Host(<String, Component Function()>{
        'bad': () => _Builds(
          (_) => fails ? throw StateError('boom\nand the second line') : _good,
        ),
        'other': () => _good,
      });
      // The mount has logged it once.
      host.log.clear();

      final List<Map<String, Object?>> reads = <Map<String, Object?>>[
        for (int number = 1; number <= 3; number++) host.read(),
      ];
      for (final Map<String, Object?> read in reads) {
        expect(read, <String, Object?>{
          'bad': _error('Bad state: boom', 'building _Builds'),
          'other': _goodFragment,
        });
      }
      expect(host.log, hasLength(3));
      // The log has all of the text.
      expect(host.log.last, contains('and the second line'));

      fails = false;
      expect(host.read(), <String, Object?>{
        'bad': _goodFragment,
        'other': _goodFragment,
      });
      expect(host.log, hasLength(3));
    });

    _test('an error fragment is the caller\'s to change', () async {
      final _Host host = _Host(<String, Component Function()>{
        'source': () => throw StateError('boom'),
        'build': () => _Builds((_) => throw StateError('boom')),
      });
      final Map<String, Object?> before = host.read();
      final String text = jsonEncode(before);

      for (final Object? fragment in before.values) {
        ((fragment! as Map<String, Object?>)['error']! as Map<String, Object?>)
            .clear();
      }

      expect(jsonEncode(host.read()), text);
    });

    _test(
      'a failure beneath the top Node is read in the place of that part',
      () async {
        final _Value<Object?> at = _Value<Object?>('first');
        final _Counts other = _Counts();
        final _Host host = _Host(<String, Component Function()>{
          'bad': () => _Shows(
            at,
            (Object? at) => Node(
              'bad',
              children: <Component>[
                const Field('ok', true),
                JsonData('at', at),
              ],
            ),
          ),
          'other': () => _Probe(other, watchesClock: true),
        });
        expect(host.read()['bad'], <String, Object?>{
          'ok': true,
          'at': 'first',
        });

        at.set(DateTime(2020));
        for (int number = 2; number <= 4; number++) {
          expect(host.read(), <String, Object?>{
            'bad': <String, Object?>{
              'ok': true,
              'error-1': _part(startsWith('Invalid argument')),
            },
            'other': <String, Object?>{'observation': number},
          });
          expect(host.log.single, startsWith('perception of bad failed: '));
        }

        at.set('last');
        expect(host.read()['bad'], <String, Object?>{'ok': true, 'at': 'last'});
        expect(host.log, hasLength(1));
        expect(other.inits, 1);
        expect(other.disposals, 0);
      },
    );

    _test('a part that nothing marks stays an error and is logged '
        'once', () async {
      Object? at = DateTime(2020);
      final _Host host = _Host(<String, Component Function()>{
        'bad': () => _Builds(
          (_) => Node(
            'bad',
            children: <Component>[_Builds((_) => JsonData('at', at))],
          ),
        ),
        'other': () => _good,
      });
      void expectError() {
        expect(host.read(), <String, Object?>{
          'bad': <String, Object?>{
            'error-1': _part(startsWith('Invalid argument')),
          },
          'other': _goodFragment,
        });
        expect(host.log.single, startsWith('perception of bad failed: '));
      }

      for (int reads = 1; reads <= 3; reads++) {
        expectError();
      }

      // The fault is over, and nothing tells the part.
      at = 'over';
      expectError();
    });

    _test('a part that throws is read as an error beside the others and their '
        'State stays', () async {
      final _Counts counts = _Counts();
      final _Value<bool> fails = _Value<bool>(false);
      final _Host host = _Host(<String, Component Function()>{
        'a': () => Node(
          'a',
          children: <Component>[
            const Field('ok', true),
            _Probe(counts, watchesClock: true),
            _Shows(
              fails,
              (bool fails) => fails
                  ? throw StateError('no part')
                  : const Field('part', 'fine'),
            ),
          ],
        ),
      });
      expect(host.read(), <String, Object?>{
        'a': <String, Object?>{
          'ok': true,
          'probe': <String, Object?>{'observation': 1},
          'part': 'fine',
        },
      });

      fails.set(true);
      for (int number = 2; number <= 4; number++) {
        expect(host.read(), <String, Object?>{
          'a': <String, Object?>{
            'ok': true,
            'probe': <String, Object?>{'observation': number},
            'error-1': _part(
              'Bad state: no part',
              context: startsWith('building _ShowsValue<bool>#'),
            ),
          },
        });
      }
      expect(host.log, hasLength(1));

      fails.set(false);
      expect(host.read(), <String, Object?>{
        'a': <String, Object?>{
          'ok': true,
          'probe': <String, Object?>{'observation': 5},
          'part': 'fine',
        },
      });
      expect(counts.inits, 1);
      expect(counts.disposals, 0);
      expect(host.log, hasLength(1));
    });

    _test('an error that a dispose throws is logged and costs no '
        'State', () async {
      final _Counts kept = _Counts();
      final _Counts taken = _Counts()..failsInDispose = true;
      final _Value<bool> shows = _Value<bool>(true);
      final _Host host = _Host(<String, Component Function()>{
        'a': () => Node(
          'a',
          children: <Component>[
            Node('kept', children: <Component>[_Probe(kept)]),
            _Shows(
              shows,
              (bool shows) =>
                  shows ? _Probe(taken) : const Field('after', 'new'),
            ),
          ],
        ),
      });
      const Map<String, Object?> probe = <String, Object?>{
        'probe': <String, Object?>{'observation': null},
      };
      expect(host.read(), <String, Object?>{
        'a': <String, Object?>{'kept': probe, ...probe},
      });

      shows.set(false);
      for (int reads = 1; reads <= 2; reads++) {
        expect(host.read(), <String, Object?>{
          'a': <String, Object?>{'kept': probe, 'after': 'new'},
        });
      }

      expect(taken.disposals, 1);
      expect(host.log.single, contains('no dispose'));
      expect(kept.inits, 1);
      expect(kept.disposals, 0);
    });

    _test('an error no component holds is read as an error and never as the '
        'earlier data', () async {
      bool fails = false;
      final _Value<int> value = _Value<int>(1);
      final _Host host = _Host(<String, Component Function()>{
        'top': () => _watching(value, () => fails),
        'beneath': () => Node(
          'beneath',
          children: <Component>[_watching(value, () => fails)],
        ),
        'other': () => _good,
      });
      Map<String, Object?> shows(int value) => <String, Object?>{
        'top': <String, Object?>{'value': value},
        'beneath': <String, Object?>{
          'depends': <String, Object?>{'value': value},
        },
        'other': _goodFragment,
      };
      expect(host.read(), shows(1));

      fails = true;
      value.set(2);
      // The first read has the error of the change. Each after it has that of a
      // fresh mount, which the component above holds.
      for (int reads = 1; reads <= 3; reads++) {
        expect(host.read(), <String, Object?>{
          'top': _error('Bad state: no dependencies', 'building _Depends'),
          'beneath': _error('Bad state: no dependencies', 'building _Depends'),
          'other': _goodFragment,
        });
        expect(host.log, hasLength(2 * reads));
        expect(host.tree.project('beneath'), isNull);
      }

      // Nothing marks a component: the value is the same.
      fails = false;
      expect(host.read(), shows(2));
      value.set(3);
      expect(host.read(), shows(3));
      expect(host.log, hasLength(6));
    });

    _test('errors no component holds end each with its own cause', () async {
      final _Value<int> value = _Value<int>(1);
      bool first = false;
      bool second = false;
      final _Host host = _Host(<String, Component Function()>{
        'a': () => Node(
          'a',
          children: <Component>[
            Node('one', children: <Component>[_watching(value, () => first)]),
            _Wrapped(_watching(value, () => second)),
          ],
        ),
      });
      host.read();
      final Map<String, Object?> error = _error(
        'Bad state: no dependencies',
        'building _Depends',
      );

      first = second = true;
      value.set(2);
      for (int reads = 1; reads <= 2; reads++) {
        expect(host.read()['a'], error);
      }
      first = false;
      for (int reads = 1; reads <= 2; reads++) {
        expect(host.read()['a'], error);
      }
      second = false;
      const Map<String, Object?> depends = <String, Object?>{
        'depends': <String, Object?>{'value': 2},
      };
      expect(host.read()['a'], <String, Object?>{'one': depends, ...depends});
    });

    _test('an error no component holds leaves a part that had failed before it '
        'an error of that part', () async {
      final _Counts counts = _Counts();
      final _Value<int> value = _Value<int>(1);
      bool fails = false;
      final _Host host = _Host(<String, Component Function()>{
        'a': () => Node(
          'a',
          children: <Component>[
            // Fails at every mount, in the same way and beneath the same types.
            _watching(_Value<int>(0), () => true),
            _watching(value, () => fails),
            _Probe(counts),
          ],
        ),
      });
      host.read();

      fails = true;
      value.set(2);
      for (int reads = 1; reads <= 2; reads++) {
        expect(
          host.read()['a'],
          _error('Bad state: no dependencies', 'building _Depends'),
        );
      }

      // The first read mounts it afresh, and the others leave it mounted.
      fails = false;
      int? inits;
      for (int reads = 1; reads <= 3; reads++) {
        expect(host.read()['a'], <String, Object?>{
          'error-1': _part(
            'Bad state: no dependencies',
            context: startsWith('building _NotifierStateProvider<int>#'),
          ),
          'depends': <String, Object?>{'value': 2},
          'probe': <String, Object?>{'observation': null},
        });
        expect(counts.inits, inits ??= counts.inits);
      }
    });

    _test('an error no component holds ends with its cause also when a part '
        'like it that had failed before recovers first', () async {
      final _Counts counts = _Counts();
      final _Value<int> value = _Value<int>(1);
      bool first = true;
      bool second = false;
      final _Host host = _Host(<String, Component Function()>{
        'a': () => Node(
          'a',
          children: <Component>[
            _watching(_Value<int>(0), () => first, name: 'first'),
            _watching(value, () => second, name: 'second'),
            _Probe(counts),
          ],
        ),
      });
      host.read();
      final Map<String, Object?> error = _error(
        'Bad state: no dependencies',
        'building _Depends',
      );

      second = true;
      value.set(2);
      for (int reads = 1; reads <= 2; reads++) {
        expect(host.read()['a'], error);
      }
      first = false;
      for (int reads = 1; reads <= 2; reads++) {
        expect(host.read()['a'], error);
      }

      // Nothing marks the part: the value is the same.
      second = false;
      int? inits;
      for (int reads = 1; reads <= 3; reads++) {
        expect(host.read()['a'], <String, Object?>{
          'first': <String, Object?>{'value': 0},
          'second': <String, Object?>{'value': 2},
          'probe': <String, Object?>{'observation': null},
        });
        expect(counts.inits, inits ??= counts.inits);
      }
    });

    _test('an error no component holds is over when only a part like it '
        'fails', () async {
      final _Counts counts = _Counts();
      final _Value<int> value = _Value<int>(1);
      bool first = false;
      bool second = false;
      final _Host host = _Host(<String, Component Function()>{
        'a': () => Node(
          'a',
          children: <Component>[
            _watching(_Value<int>(0), () => first, name: 'first'),
            _watching(value, () => second, name: 'second'),
            _Probe(counts),
          ],
        ),
      });
      host.read();
      second = true;
      value.set(2);
      expect(
        host.read()['a'],
        _error('Bad state: no dependencies', 'building _Depends'),
      );

      second = false;
      first = true;
      int? inits;
      for (int reads = 1; reads <= 3; reads++) {
        expect(host.read()['a'], <String, Object?>{
          'error-1': _part(
            'Bad state: no dependencies',
            context: startsWith('building _NotifierStateProvider<int>#'),
          ),
          'second': <String, Object?>{'value': 2},
          'probe': <String, Object?>{'observation': null},
        });
        expect(counts.inits, inits ??= counts.inits);
      }
    });

    _test('an error no component holds is known by the key of its part when '
        'that part moves', () async {
      final _Value<int> value = _Value<int>(1);
      final Set<String> failing = <String>{};
      List<String> names = <String>['x', 'y'];
      final _Host host = _Host(<String, Component Function()>{
        'a': () => _Builds(
          (_) => Node(
            'a',
            children: <Component>[
              for (final String name in names)
                _Wrapped(
                  _watching(value, () => failing.contains(name), name: name),
                  key: ValueKey<String>(name),
                ),
            ],
          ),
        ),
      });
      host.read();
      final Map<String, Object?> error = _error(
        'Bad state: no dependencies',
        'building _Depends',
      );

      failing.add('x');
      value.set(2);
      expect(host.read()['a'], error);
      names = <String>['w', 'y', 'x'];
      for (int reads = 1; reads <= 2; reads++) {
        expect(host.read()['a'], error);
      }
      failing.clear();
      expect(host.read()['a'], <String, Object?>{
        for (final String name in names) name: <String, Object?>{'value': 2},
      });
    });

    for (final (String kind, Key Function() create)
        in <(String, Key Function())>[
          ('GlobalKey', GlobalKey.new),
          ('ObjectKey', () => ObjectKey(Object())),
        ]) {
      _test('an error no component holds ends with its cause also beneath the '
          '$kind that a State keeps', () async {
        final _Counts counts = _Counts();
        final _Value<int> value = _Value<int>(1);
        final Set<String> failing = <String>{};
        final _Host host = _Host(<String, Component Function()>{
          // Each fresh mount makes the keys anew.
          'a': () => _Keeps<Map<String, Key>>(
            () => <String, Key>{'x': create(), 'y': create()},
            (Map<String, Key> keys) => Node(
              'a',
              children: <Component>[
                for (final MapEntry<String, Key>(key: name, value: key)
                    in keys.entries)
                  _Wrapped(
                    _watching(value, () => failing.contains(name), name: name),
                    key: key,
                  ),
                _Probe(counts),
              ],
            ),
          ),
        });
        host.read();

        failing.add('y');
        value.set(2);
        for (int reads = 1; reads <= 3; reads++) {
          expect(
            host.read()['a'],
            _error('Bad state: no dependencies', 'building _Depends'),
          );
        }

        // Nothing marks the part: the value is the same. The one beside it that
        // fails from now on is a failed part, and the rest stays mounted.
        failing
          ..clear()
          ..add('x');
        int? inits;
        for (int reads = 1; reads <= 3; reads++) {
          expect(host.read()['a'], <String, Object?>{
            'error-1': _part(
              'Bad state: no dependencies',
              context: startsWith('building _NotifierStateProvider<int>#'),
            ),
            'y': <String, Object?>{'value': 2},
            'probe': <String, Object?>{'observation': null},
          });
          expect(counts.inits, inits ??= counts.inits);
        }
      });
    }

    _test('an error no component holds is over when its part is gone and one '
        'with another key fails in its position', () async {
      final _Counts counts = _Counts();
      final _Value<int> value = _Value<int>(1);
      final Set<String> failing = <String>{};
      List<String> names = <String>['x', 'y'];
      final _Host host = _Host(<String, Component Function()>{
        'a': () => _Builds(
          (_) => Node(
            'a',
            children: <Component>[
              for (final String name in names)
                _Wrapped(
                  _watching(value, () => failing.contains(name), name: name),
                  key: ValueKey<String>(name),
                ),
              _Probe(counts),
            ],
          ),
        ),
      });
      host.read();
      failing.add('x');
      value.set(2);
      expect(
        host.read()['a'],
        _error('Bad state: no dependencies', 'building _Depends'),
      );

      names = <String>['y'];
      failing.add('y');
      int? inits;
      for (int reads = 1; reads <= 3; reads++) {
        expect(host.read()['a'], <String, Object?>{
          'error-1': _part(
            'Bad state: no dependencies',
            context: startsWith('building _NotifierStateProvider<int>#'),
          ),
          'probe': <String, Object?>{'observation': null},
        });
        expect(counts.inits, inits ??= counts.inits);
      }
    });

    _test('an error no component holds waits while a part around it fails by '
        'itself', () async {
      final _Counts counts = _Counts();
      final _Value<int> value = _Value<int>(1);
      final _Value<bool> around = _Value<bool>(false);
      bool fails = false;
      final _Host host = _Host(<String, Component Function()>{
        'a': () => Node(
          'a',
          children: <Component>[
            _Shows<bool>(
              around,
              (bool broken) => broken
                  ? throw StateError('no part')
                  : _watching(value, () => fails),
            ),
            _Probe(counts),
          ],
        ),
      });
      host.read();
      final Map<String, Object?> error = _error(
        'Bad state: no dependencies',
        'building _Depends',
      );

      fails = true;
      value.set(2);
      expect(host.read()['a'], error);

      // Only the part around it fails now, so the rest stays.
      around.set(true);
      int? inits;
      for (int reads = 1; reads <= 3; reads++) {
        expect(host.read()['a'], <String, Object?>{
          'error-1': _part(
            'Bad state: no part',
            context: startsWith('building _ShowsValue<bool>#'),
          ),
          'probe': <String, Object?>{'observation': null},
        });
        expect(counts.inits, inits ??= counts.inits);
      }

      // That part is back, and what is in it fails still.
      around.set(false);
      for (int reads = 1; reads <= 2; reads++) {
        expect(host.read()['a'], error);
      }
      fails = false;
      expect(host.read()['a'], <String, Object?>{
        'depends': <String, Object?>{'value': 2},
        'probe': <String, Object?>{'observation': null},
      });
    });

    for (final (Object thrown, String message) in <(Object, String)>[
      (StateError('a\tb\nmore'), 'Bad state: a\tb'),
      (const _Empty(), '_Empty'),
      (_Mute(), '_Mute'),
    ]) {
      _test('an error no component holds is the same from read to read, with '
          'the message ${jsonEncode(message)}', () async {
        final _Value<int> value = _Value<int>(1);
        bool fails = false;
        final _Host host = _Host(<String, Component Function()>{
          'a': () => Node(
            'a',
            children: <Component>[
              _watching(value, () => fails, throws: thrown),
            ],
          ),
        });
        host.read();
        fails = true;
        value.set(2);
        for (int reads = 1; reads <= 3; reads++) {
          expect(host.read()['a'], _error(message, 'building _Depends'));
        }
      });
    }

    _test(
      'two children of one name are read as an error while the fault lasts',
      () => _expectRefusedPaint(
        fault: const Node(
          'a',
          children: <Component>[Field('x', 1), Field('x', 2)],
        ),
        says: 'two children named "x"',
      ),
    );

    _test(
      'two data at the top are read as an error while the fault lasts',
      () => _expectRefusedPaint(
        fault: const Fragment(children: <Component>[Node('a'), Node('b')]),
        says: 'shows 2 at its top',
      ),
    );

    _test('a refused paint never brings the earlier fragment back when nothing '
        'changes', () async {
      // The component reads a plain holder and hears only this notifier.
      Component shown = _good;
      final _Value<int> mark = _Value<int>(0);
      final _Host host = _Host(<String, Component Function()>{
        'a': () => _Shows(mark, (_) => shown),
        'other': () => _good,
      });
      expect(host.read(), <String, Object?>{
        'a': _goodFragment,
        'other': _goodFragment,
      });

      shown = const Node(
        'a',
        children: <Component>[Field('x', 1), Field('x', 2)],
      );
      mark.set(1);
      for (int reads = 1; reads <= 3; reads++) {
        expect(host.read(), <String, Object?>{
          'a': _error(
            contains('two children named "x"'),
            'writing the fragment of a',
          ),
          'other': _goodFragment,
        });
        expect(host.log, hasLength(reads));
        expect(host.log.last, startsWith('perception of a failed: '));
      }

      shown = const Node('a', children: <Component>[Field('x', 3)]);
      expect(host.read()['a'], <String, Object?>{'x': 3});
      expect(host.log, hasLength(3));
    });

    _test('an initState that throws costs only its own namespace', () async {
      final _Counts bad = _Counts()..failsInInit = true;
      final _Counts other = _Counts();
      final _Host host = _Host(<String, Component Function()>{
        'bad': () => _Probe(bad),
        'other': () => _Probe(other),
      });

      for (int reads = 1; reads <= 2; reads++) {
        expect(host.read(), <String, Object?>{
          'bad': _error('Bad state: no init', 'building _Perception'),
          'other': <String, Object?>{'observation': null},
        });
        expect(host.log.last, startsWith('perception of bad failed: '));
        expect(host.log.last, contains('no init'));
      }

      bad.failsInInit = false;
      expect(host.read().keys, <String>['bad', 'other']);
      expect(other.inits, 1);
      expect(other.disposals, 0);
    });

    _test('a Field that is given a list costs only its own namespace, also '
        'when the source gave the Node itself', () async {
      final _Host host = _Host(<String, Component Function()>{
        'bad': () => const Node(
          'bad',
          children: <Component>[
            Field('list', <int>[1]),
          ],
        ),
        'other': () => _good,
      });

      expect(host.read(), <String, Object?>{
        'bad': _error(startsWith('Invalid argument'), 'building _Perception'),
        'other': _goodFragment,
      });
      expect(host.log.last, startsWith('perception of bad failed: '));
    });

    _test('a failure between two reads that is over by the second is not '
        'seen', () async {
      final _Counts counts = _Counts();
      final _Value<bool> fails = _Value<bool>(false);
      final _Host host = _Host(<String, Component Function()>{
        'a': () => _Shows(
          fails,
          (bool fails) => fails ? throw StateError('boom') : _good,
          counts: counts,
        ),
        'other': () => _good,
      });
      host.read();

      fails.set(true);
      await pumpEventQueue();
      expect(host.log, isEmpty);

      fails.set(false);
      expect(host.read(), <String, Object?>{
        'a': _goodFragment,
        'other': _goodFragment,
      });
      expect(host.log, isEmpty);
      expect(counts.inits, 1);
      expect(counts.disposals, 0);
    });

    _test('a NaN is read as an error and its State stays', () async {
      final _Counts counts = _Counts();
      final _Value<double> value = _Value<double>(1.5);
      final _Host host = _Host(<String, Component Function()>{
        'a': () => _Shows(
          value,
          (double value) =>
              Node('a', children: <Component>[Field('value', value)]),
          counts: counts,
        ),
        'other': () => _good,
      });
      host.read();

      for (final double bad in <double>[double.nan, double.infinity]) {
        value.set(bad);
        host.log.clear();
        expect(host.read(), <String, Object?>{
          'a': _error(contains('$bad'), 'writing the fragment of a'),
          'other': _goodFragment,
        });
        expect(host.log.single, startsWith('perception of a failed: '));
        expect(host.tree.project('a'), isNull);
      }

      value.set(2.5);
      expect(host.read()['a'], <String, Object?>{'value': 2.5});
      expect(counts.inits, 1);
      expect(counts.disposals, 0);
    });

    _test('a source that throws is read as an error in its place and is not '
        'called again', () async {
      int calls = 0;
      final _Host host = _Host(<String, Component Function()>{
        'bad': () {
          calls++;
          throw StateError('no component');
        },
        'other': () => _good,
      });
      expect(host.log.single, startsWith('perception of bad failed: '));
      expect(host.log.single, contains('no component'));

      for (int reads = 1; reads <= 3; reads++) {
        final Map<String, Object?> read = host.read();
        expect(read, <String, Object?>{
          'bad': _error(
            'Bad state: no component',
            'building the perception of bad',
          ),
          'other': _goodFragment,
        });
        expect(read.keys, <String>['bad', 'other']);
      }
      expect(host.tree.project('bad'), isNull);
      expect(calls, 1);
      expect(host.log, hasLength(1));
    });

    _test('a log that throws costs no observation', () async {
      final ObservationTree tree = ObservationTree(
        sources: <String, Component Function()>{
          'bad': () => _Builds((_) => throw StateError('boom')),
          'other': () => _good,
        },
        log: (_) => throw StateError('no log'),
      );
      addTearDown(tree.dispose);

      expect(tree.read(), <String, Object?>{
        'bad': _error('Bad state: boom', 'building _Builds'),
        'other': _goodFragment,
      });
    });

    _test(
      'an exception with no text of its own is named by its type',
      () async {
        final _Host host = _Host(<String, Component Function()>{
          'source': () => throw _Mute(),
          'empty': () => throw const _Empty(),
          'bad': () => _Builds((_) => throw _Mute()),
          'other': () => _good,
        });

        expect(host.read(), <String, Object?>{
          'source': _error('_Mute', 'building the perception of source'),
          'empty': _error('_Empty', 'building the perception of empty'),
          'bad': _error('_Mute', 'building _Builds'),
          'other': _goodFragment,
        });
        expect(host.log.last, startsWith('perception of bad failed: _Mute'));
      },
    );

    _test('an error of a State that is disposed with the tree names no '
        'namespace', () async {
      final _Counts counts = _Counts()..failsInDispose = true;
      final _Host host = _Host(<String, Component Function()>{
        'a': () => _Probe(counts),
      });
      host.read();

      host.tree.dispose();

      expect(host.log.single, startsWith('observation tree: '));
      expect(host.log.single, contains('no dispose'));
    });
  });

  group('a fragment', () {
    _test('holds the members of the top Node without its name', () async {
      const Component component = _Wrapped(
        Node(
          'r',
          children: <Component>[
            Field('s', 'a"é'),
            Field('none', null),
            Field('n', 1.5),
            JsonData('list', <Object?>[
              <String, Object?>{
                'id': 1,
                'rect': <Object?>[0, 0.5],
              },
              <Object?>[],
            ]),
            JsonData('map', <String, Object?>{
              'z': 1,
              'a': <String, Object?>{'b': true},
            }),
            Node('group', children: <Component>[Field('ok', true)]),
            Node('empty'),
          ],
        ),
      );

      expect(
        jsonEncode(_readOne(component)),
        r'{"s":"a\"é","none":null,"n":1.5,'
        '"list":[{"id":1,"rect":[0,0.5]},[]],'
        '"map":{"z":1,"a":{"b":true}},'
        '"group":{"ok":true},"empty":{}}',
      );
    });

    _test('is an empty map for a top that is no Node', () async {
      expect(_readOne(const Field('alone', 1)), <String, Object?>{});
    });

    _test('holds an enum by its name', () async {
      const Component component = Node(
        'r',
        children: <Component>[
          JsonData('map', <String, Object?>{'e': _Mode.slow}),
        ],
      );

      expect(_readOne(component), <String, Object?>{
        'map': <String, Object?>{'e': 'slow'},
      });
    });
  });

  group('a revision', () {
    _test('names every reply and stays while nothing changed', () async {
      final _Value<int> value = _Value<int>(1);
      final ObservationTree tree = _Host(<String, Component Function()>{
        'a': () => _Shows(value, _count),
      }).tree;

      final ObservationReply first = tree.observe();
      expect(first.revision, matches(RegExp(r'^[a-z0-9]+-1$')));
      expect(first.base, isNull);
      expect(first.changes, isNull);
      expect(first.toJson(), <String, Object?>{
        'revision': first.revision,
        'document': <String, Object?>{
          'a': <String, Object?>{'count': 1},
        },
      });
      expect(first.toJson().keys, <String>['revision', 'document']);

      expect(tree.observe().revision, first.revision);
      value.set(2);
      final String word = first.revision.split('-').first;
      expect(tree.observe().revision, '$word-2');
    });

    _test('that is the newest gives no changes when nothing changed', () async {
      final ObservationTree tree = _Host(<String, Component Function()>{
        'a': () => _good,
      }).tree;
      final String newest = tree.observe().revision;

      final ObservationReply reply = tree.observe(since: newest);

      expect(reply.revision, newest);
      expect(reply.base, newest);
      expect(reply.changes, isEmpty);
      expect(reply.document, <String, Object?>{'a': _goodFragment});
      expect(reply.toJson(), <String, Object?>{
        'revision': newest,
        'base': newest,
        'changes': <Object?>[],
      });
      expect(reply.toJson().keys, <String>['revision', 'base', 'changes']);
    });

    _test('counts a top that is no Node as an empty fragment', () async {
      final _Value<Component> shown = _Value<Component>(const Field('top', 1));
      final ObservationTree tree = _Host(<String, Component Function()>{
        'a': () => _Shows(shown, (Component shown) => shown),
      }).tree;
      final ObservationReply one = tree.observe();
      expect(one.document, <String, Object?>{'a': <String, Object?>{}});

      shown.set(const Field('top', 2));
      final ObservationReply two = tree.observe(since: one.revision);
      expect(two.revision, one.revision);
      expect(two.changes, isEmpty);

      shown.set(_good);
      final ObservationReply node = tree.observe(since: two.revision);
      expect(node.revision, isNot(two.revision));
      expect(node.document, <String, Object?>{'a': _goodFragment});
      _expectApplies(node, two.document);

      shown.set(const Field('top', 3));
      final ObservationReply back = tree.observe(since: node.revision);
      expect(back.revision, isNot(node.revision));
      expect(back.document, one.document);
      _expectApplies(back, node.document);
    });

    _test('stays for a new order of members and not for a new order of '
        'items', () async {
      Component keyed(String name) =>
          Field(name, name, key: ValueKey<String>(name));
      final _Value<List<String>> members = _Value<List<String>>(<String>[
        'x',
        'y',
      ]);
      final _Value<List<String>> items = _Value<List<String>>(<String>[
        'x',
        'y',
        'z',
      ]);
      final ObservationTree tree = _Host(<String, Component Function()>{
        'members': () => _Shows(
          members,
          (List<String> names) =>
              Node('m', children: names.map(keyed).toList()),
        ),
        'items': () => _Shows(
          items,
          (List<String> names) => Node(
            'i',
            children: <Component>[
              Sequence('list', children: names.map(keyed).toList()),
            ],
          ),
        ),
      }).tree;
      final ObservationReply first = tree.observe();

      members.set(<String>['y', 'x']);
      final ObservationReply turned = tree.observe(since: first.revision);
      expect(turned.document['members']!.keys, <String>['y', 'x']);
      expect(turned.revision, first.revision);
      expect(turned.changes, isEmpty);

      items.set(<String>['z', 'x', 'y']);
      final ObservationReply moved = tree.observe(since: first.revision);
      expect(moved.revision, isNot(first.revision));
      expect(moved.changes!.single, <String, Object?>{
        'op': 'move',
        'from': '/items/list/2',
        'path': '/items/list/0',
      });
      _expectApplies(moved, first.document);
    });

    _test('gives each of two readers the changes from its own', () async {
      final _Value<int> value = _Value<int>(0);
      final ObservationTree tree = _Host(<String, Component Function()>{
        'a': () => _Shows(value, _count),
        'b': () => _good,
      }).tree;
      final ObservationReply start = tree.observe();
      final List<String> revisions = <String>[start.revision, start.revision];
      final List<Object?> documents = <Object?>[start.document, start.document];

      for (int state = 1; state <= 4; state++) {
        value.set(state);
        final int reader = state % 2;
        final ObservationReply reply = tree.observe(since: revisions[reader]);
        expect(reply.base, revisions[reader]);
        documents[reader] = applyJsonPatch(documents[reader], reply.changes!);
        expect(documents[reader], reply.document);
        revisions[reader] = reply.revision;
      }
      // The one that did not ask last is a revision behind, and catches up.
      expect(revisions[1], isNot(revisions[0]));
      final ObservationReply last = tree.observe(since: revisions[1]);
      documents[1] = applyJsonPatch(documents[1], last.changes!);

      final Map<String, Object?> newest = <String, Object?>{
        'a': <String, Object?>{'count': 4},
        'b': _goodFragment,
      };
      expect(documents, <Object?>[newest, newest]);
      expect(last.revision, revisions[0]);
    });

    _test('is dropped when it went unused for longest', () async {
      final _Value<int> value = _Value<int>(1);
      final ObservationTree tree = _Host(<String, Component Function()>{
        'a': () => _Shows(value, _count),
      }).tree;
      final List<ObservationReply> made = <ObservationReply>[
        for (int count = 1; count <= 9; count++)
          (() {
            value.set(count);
            return tree.observe();
          })(),
      ];
      expect(<String>{
        for (final ObservationReply reply in made) reply.revision,
      }, hasLength(9));

      final ObservationReply first = tree.observe(since: made[0].revision);
      expect(first.base, isNull);
      expect(first.changes, isNull);
      expect(first.revision, made.last.revision);
      expect(first.document, made.last.document);

      final ObservationReply second = tree.observe(since: made[1].revision);
      expect(second.base, made[1].revision);
      _expectApplies(second, made[1].document);

      for (int count = 10; count <= 17; count++) {
        value.set(count);
        final ObservationReply reply = tree.observe(since: made[1].revision);
        expect(reply.base, made[1].revision);
        expect(reply.changes, <Object?>[
          <String, Object?>{
            'op': 'replace',
            'path': '/a/count',
            'value': count,
          },
        ]);
      }
      // One that nobody named since is gone.
      expect(tree.observe(since: made[2].revision).base, isNull);
    });

    _test('of another tree is unknown', () async {
      final Map<String, Component Function()> sources =
          <String, Component Function()>{'a': () => _good};
      final String other = _Host(sources).tree.observe().revision;
      final ObservationTree tree = _Host(sources).tree;
      tree.observe();

      final ObservationReply reply = tree.observe(since: other);

      expect(reply.revision, isNot(other));
      expect(reply.base, isNull);
      expect(reply.changes, isNull);
      expect(reply.toJson()['document'], <String, Object?>{'a': _goodFragment});
    });

    _test('escapes its namespace in a path', () async {
      final _Value<int?> value = _Value<int?>(null);
      Component show(int? value) =>
          value == null ? const Fragment() : _count(value);
      final ObservationTree tree = _Host(<String, Component Function()>{
        'a/b': () => _Shows(value, show),
        'c~d': () => _Shows(value, show),
      }).tree;
      final ObservationReply empty = tree.observe();

      value.set(1);
      final ObservationReply joined = tree.observe(since: empty.revision);
      expect(_paths(joined), <String>['/a~1b', '/c~0d']);
      _expectApplies(joined, empty.document);

      value.set(2);
      final ObservationReply changed = tree.observe(since: joined.revision);
      expect(_paths(changed), <String>['/a~1b/count', '/c~0d/count']);
      _expectApplies(changed, joined.document);
    });

    _test('writes a namespace whole when it comes, goes, fails and '
        'recovers', () async {
      final _Value<Component> shown = _Value<Component>(const Fragment());
      final ObservationTree tree = _Host(<String, Component Function()>{
        'a': () => _Shows(shown, (Component shown) => shown),
        'other': () => _good,
      }).tree;
      ObservationReply last = tree.observe();
      void expectChanges(List<Map<String, Object?>> changes) {
        final ObservationReply reply = tree.observe(since: last.revision);
        expect(reply.base, last.revision);
        expect(reply.changes, changes);
        expect(reply.revision == last.revision, changes.isEmpty);
        _expectApplies(reply, last.document);
        last = reply;
      }

      Map<String, Object?> add(Map<String, Object?> value) => <String, Object?>{
        'op': 'add',
        'path': '/a',
        'value': value,
      };
      const Map<String, Object?> remove = <String, Object?>{
        'op': 'remove',
        'path': '/a',
      };
      final Map<String, Object?> one = _error(
        'Bad state: one',
        'building _Builds',
      );
      final Map<String, Object?> two = _error(
        'Bad state: two',
        'building _Builds',
      );

      shown.set(_good);
      expectChanges(<Map<String, Object?>>[add(_goodFragment)]);
      shown.set(const Fragment());
      expectChanges(<Map<String, Object?>>[remove]);
      shown.set(_good);
      expectChanges(<Map<String, Object?>>[add(_goodFragment)]);

      shown.set(_Builds((_) => throw StateError('one')));
      expectChanges(<Map<String, Object?>>[remove, add(one)]);
      expectChanges(<Map<String, Object?>>[]);
      shown.set(_Builds((_) => throw StateError('two')));
      expectChanges(<Map<String, Object?>>[remove, add(two)]);
      shown.set(_good);
      expectChanges(<Map<String, Object?>>[remove, add(_goodFragment)]);

      // A failure that is over by the next read was never built.
      shown.set(_Builds((_) => throw StateError('between')));
      await pumpEventQueue();
      shown.set(_good);
      expectChanges(<Map<String, Object?>>[]);

      // The top is another one, or has another name.
      shown.set(const Node('new', children: <Component>[Field('ok', false)]));
      expectChanges(<Map<String, Object?>>[
        remove,
        add(<String, Object?>{'ok': false}),
      ]);
    });

    _test('is the caller\'s to change', () async {
      final _Value<int> value = _Value<int>(1);
      final ObservationTree tree = _Host(<String, Component Function()>{
        'a': () => _Shows(value, (int value) {
          return Node(
            'a',
            children: <Component>[
              Sequence(
                'list',
                children: <Component>[
                  for (int i = 0; i < value; i++)
                    Node(
                      'item',
                      key: ValueKey<int>(i),
                      children: <Component>[Field('i', i)],
                    ),
                ],
              ),
            ],
          );
        }),
        'bad': () => throw StateError('boom'),
      }).tree;
      final String first = tree.observe().revision;
      value.set(2);
      final ObservationReply reply = tree.observe(since: first);
      final String text = jsonEncode(<Object?>[reply.document, reply.changes]);

      (reply.changes!.single['value']! as Map<String, Object?>).clear();
      reply.changes!.single.clear();
      reply.changes!.clear();
      (reply.document['a']!['list']! as List<Object?>).clear();
      (reply.document['bad']!['error']! as Map<String, Object?>).clear();
      reply.document.clear();

      final ObservationReply next = tree.observe(since: first);
      expect(jsonEncode(<Object?>[next.document, next.changes]), text);
      expect(next.revision, reply.revision);
      tree.observe(since: next.revision).changes!.add(<String, Object?>{});
      expect(tree.observe(since: next.revision).changes, isEmpty);
    });

    _test('is not given after dispose', () async {
      final ObservationTree tree = _Host(<String, Component Function()>{
        'a': () => _good,
      }).tree;
      final String revision = tree.observe().revision;

      tree.dispose();

      expect(tree.observe, throwsStateError);
      expect(() => tree.observe(since: revision), throwsStateError);
    });
  });

  group('project', () {
    _test('project gives null for a namespace that failed whole or shows '
        'nothing', () async {
      final _Value<Component> shown = _Value<Component>(_good);
      final _Host host = _Host(<String, Component Function()>{
        'a': () => _Shows(shown, (Component shown) => shown),
        'other': () => _good,
      });
      void show(Component next) {
        shown.set(_good);
        host.read();
        expect(host.tree.project('a')!.properties.single.name, 'ok');
        shown.set(next);
        host.read();
        expect(host.tree.project('other')!.properties.single.name, 'ok');
      }

      show(
        const Node('a', children: <Component>[Field('x', 1), Field('x', 2)]),
      );
      expect(host.tree.project('a'), isNull);
      show(_Builds((_) => throw StateError('boom')));
      expect(host.tree.project('a'), isNull);
      show(const Fragment());
      expect(host.tree.project('a'), isNull);

      // A part that failed leaves the rest, and is there as what it is.
      show(Node('a', children: <Component>[JsonData('at', DateTime(2020))]));
      expect(host.tree.project('a')!.properties.single.name, 'at');
    });

    _test('gives null before a read, for an unknown namespace and for a top '
        'that shows no Node', () async {
      final _Host host = _Host(<String, Component Function()>{
        'field': () => const Field('alone', 1),
        'good': () => _good,
      });
      expect(host.tree.project('good'), isNull);

      expect(host.read(), containsPair('field', <String, Object?>{}));
      expect(host.tree.project('field'), isNull);
      expect(host.tree.project('unknown'), isNull);
      expect(host.tree.project('good'), isNotNull);
    });

    _test('gives typed properties and nested nodes', () async {
      const List<Object?> list = <Object?>[1, 'two'];
      const Map<String, Object?> map = <String, Object?>{'k': 1};
      const DiagnosticsLevel level = DiagnosticsLevel.info;
      const ValueKey<String> key = ValueKey<String>('inner');

      final TreeNode node = _projectOne(
        const _Wrapped(
          Node(
            'r',
            children: <Component>[
              Field('s', 'text'),
              Field('i', 3),
              Field('d', 1.5),
              Field('b', true),
              Field('e', _Mode.slow),
              Field('none', null),
              JsonData('list', list),
              JsonData('map', map),
              _Wrapped(
                Node('nested', key: key, children: <Component>[Field('x', 1)]),
              ),
            ],
          ),
        ),
      );

      DiagnosticsProperty object(String name, Object? value) =>
          DiagnosticsProperty.object(
            name: name,
            level: level,
            properties: <DiagnosticsProperty>[
              DiagnosticsProperty.string(
                name: 'value',
                level: level,
                value: value.toString(),
              ),
            ],
          );

      expect(node.componentType, 'Node');
      expect(node.key, isNull);
      expect(node.properties, <DiagnosticsProperty>[
        const DiagnosticsProperty.string(
          name: 's',
          level: level,
          value: 'text',
        ),
        const DiagnosticsProperty.int(name: 'i', level: level, value: 3),
        const DiagnosticsProperty.double(name: 'd', level: level, value: 1.5),
        const DiagnosticsProperty.flag(name: 'b', level: level, value: true),
        const DiagnosticsProperty.enumValue(
          name: 'e',
          level: level,
          value: 'slow',
          enumType: '_Mode',
        ),
        object('none', null),
        object('list', list),
        object('map', map),
      ]);

      final TreeNode nested = node.children.single;
      expect(nested.key, key.toString());
      expect(nested.properties, <DiagnosticsProperty>[
        const DiagnosticsProperty.int(name: 'x', level: level, value: 1),
      ]);

      final Map<String, Object?> json = node.toJson();
      final List<Object?> children = json['children']! as List<Object?>;
      expect(json['seedType'], 'Node');
      expect((children.single! as Map<String, Object?>)['seedType'], 'Node');
    });

    _test('gives a Sequence as a node of its own', () async {
      final TreeNode sequence = _projectOne(
        const Node(
          'r',
          children: <Component>[
            Sequence('steps', children: <Component>[Field('item', 1)]),
          ],
        ),
      ).children.single;

      expect(sequence.componentType, 'Sequence');
      expect(sequence.properties.single.name, 'item');
    });

    _test('gives ids that differ in one tree and stay from read to '
        'read', () async {
      const Component component = Node(
        'r',
        children: <Component>[Node('one'), Node('two')],
      );
      final _Host host = _Host(<String, Component Function()>{
        'a': () => component,
        'b': () => component,
      });
      List<String> ids() => <String>[
        ..._ids(host.tree.project('a')!),
        ..._ids(host.tree.project('b')!),
      ];

      host.read();
      final List<String> first = ids();
      host.read();

      expect(first, hasLength(6));
      expect(first.toSet(), hasLength(6));
      expect(ids(), first);
    });
  });
}

const Node _good = Node('good', children: <Component>[Field('ok', true)]);
const Map<String, Object?> _goodFragment = <String, Object?>{'ok': true};

/// The fragment of a namespace that failed whole. [message] is the text or a
/// [Matcher] of it.
Map<String, Object?> _error(Object message, String context) =>
    <String, Object?>{
      'error': <String, Object?>{'message': message, 'context': context},
    };

/// A [Node] that holds [value] alone.
Component _count(int value) =>
    Node('counter', children: <Component>[Field('count', value)]);

/// Expects the changes of [reply] to turn [before] into its document.
void _expectApplies(ObservationReply reply, Object? before) =>
    expect(applyJsonPatch(before, reply.changes!), reply.document);

/// The path of each of the changes of [reply].
List<Object?> _paths(ObservationReply reply) => <Object?>[
  for (final Map<String, Object?> change in reply.changes!) change['path'],
];

/// What stands in the place of a part that failed, by default a [JsonData].
Map<String, Object?> _part(Object message, {Object? context}) =>
    <String, Object?>{
      'message': message,
      'context': context ?? startsWith('building JsonData#'),
    };

/// Declares a test whose [body] runs in a zone of its own, and which fails on
/// an error that reached that zone instead of the log.
void _test(String name, Future<void> Function() body) {
  test(name, () async {
    final List<Object> uncaught = <Object>[];
    Object? error;
    StackTrace? stackTrace;
    final Completer<void> done = Completer<void>();
    runZonedGuarded<void>(() async {
      try {
        await body();
      } catch (e, s) {
        error = e;
        stackTrace = s;
      } finally {
        done.complete();
      }
    }, (Object e, StackTrace _) => uncaught.add(e));
    await done.future;
    if (error != null) Error.throwWithStackTrace(error!, stackTrace!);
    await pumpEventQueue();
    expect(uncaught, isEmpty, reason: 'errors that reached the zone');
  });
}

/// Reads a good document, then one that shows [fault] twice, then a good one
/// again.
Future<void> _expectRefusedPaint({
  required Component fault,
  required String says,
}) async {
  final _Value<Component> shown = _Value<Component>(
    const Node('a', children: <Component>[Field('x', 'old')]),
  );
  final _Host host = _Host(<String, Component Function()>{
    'a': () => _Shows(shown, (Component shown) => shown),
    'other': () => _good,
  });
  expect(host.read(), <String, Object?>{
    'a': <String, Object?>{'x': 'old'},
    'other': _goodFragment,
  });

  shown.set(fault);
  for (int reads = 1; reads <= 2; reads++) {
    expect(host.read(), <String, Object?>{
      'a': _error(contains(says), 'writing the fragment of a'),
      'other': _goodFragment,
    });
    expect(host.log, hasLength(reads));
    expect(host.log.last, startsWith('perception of a failed: '));
    expect(host.log.last, contains(says));
  }

  shown.set(const Node('a', children: <Component>[Field('x', 'new')]));
  expect(host.read(), <String, Object?>{
    'a': <String, Object?>{'x': 'new'},
    'other': _goodFragment,
  });
  expect(host.log, hasLength(2));
}

Map<String, Object?> _readOne(Component component) =>
    _Host(<String, Component Function()>{'one': () => component}).read()['one']!
        as Map<String, Object?>;

TreeNode _projectOne(Component component) {
  final _Host host = _Host(<String, Component Function()>{
    'one': () => component,
  });
  host.read();
  return host.tree.project('one')!;
}

Iterable<String> _ids(TreeNode node) => <String>[
  node.id,
  for (final TreeNode child in node.children) ..._ids(child),
];

/// A tree over [sources] with what it logged. The test disposes it.
class _Host {
  _Host(Map<String, Component Function()> sources) {
    tree = ObservationTree(sources: sources, log: log.add);
    addTearDown(tree.dispose);
  }

  final List<String> log = <String>[];
  late final ObservationTree tree;

  Map<String, Object?> read() => tree.read();
}

enum _Mode { slow }

class _Mute implements Exception {
  @override
  String toString() => throw StateError('no text');
}

class _Empty implements Exception {
  const _Empty();

  @override
  String toString() => '';
}

class _Value<T> extends StateNotifier<T> {
  _Value(super.state);

  void set(T value) => state = value;
}

/// What happened to the [State] it was given to, and what is to go wrong.
class _Counts {
  int inits = 0;
  int builds = 0;
  int disposals = 0;
  bool failsInInit = false;
  bool failsInDispose = false;
}

class _Wrapped extends StatelessComponent {
  const _Wrapped(this.child, {super.key});

  final Component child;

  @override
  Component build(BuildContext context) => child;
}

class _Builds extends StatelessComponent {
  const _Builds(this.builder);

  final Component Function(BuildContext context) builder;

  @override
  Component build(BuildContext context) => builder(context);
}

/// Shows what [builder] makes of the one [T] that its [State] creates and keeps.
class _Keeps<T> extends StatefulComponent {
  const _Keeps(this.create, this.builder);

  final T Function() create;
  final Component Function(T kept) builder;

  @override
  State<_Keeps<T>> createState() => _KeepsState<T>();
}

class _KeepsState<T> extends State<_Keeps<T>> {
  late final T _kept = component.create();

  @override
  Component build(BuildContext context) => component.builder(_kept);
}

/// Shows the number of the observation when it [watchesClock], else null.
class _Probe extends StatefulComponent {
  const _Probe(this.counts, {this.watchesClock = false});

  final _Counts counts;
  final bool watchesClock;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    if (component.counts.failsInInit) throw StateError('no init');
    component.counts.inits++;
  }

  @override
  void dispose() {
    component.counts.disposals++;
    if (component.counts.failsInDispose) throw StateError('no dispose');
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    component.counts.builds++;
    return Node(
      'probe',
      children: <Component>[
        Field(
          'observation',
          component.watchesClock
              ? context.watch<ObservationTime>().number
              : null,
        ),
      ],
    );
  }
}

/// Shows [value] in a [Node] called [name], beneath a component that does not
/// watch it itself.
Component _watching(
  _Value<int> value,
  bool Function() fails, {
  String name = 'depends',
  Object? throws,
}) => _Builds(
  (_) => StateNotifierProvider<_Value<int>, int>.value(
    value: value,
    child: _Depends(fails, name, throws ?? StateError('no dependencies')),
  ),
);

/// Shows the number it watches. Its `didChangeDependencies`, which no
/// component above holds when that number changes, throws [error] while [fails]
/// is true.
class _Depends extends StatefulComponent {
  const _Depends(this.fails, this.name, this.error);

  final bool Function() fails;
  final String name;
  final Object error;

  @override
  State<_Depends> createState() => _DependsState();
}

class _DependsState extends State<_Depends> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (component.fails()) throw component.error;
  }

  @override
  Component build(BuildContext context) => Node(
    component.name,
    children: <Component>[Field('value', context.watch<int>())],
  );
}

/// Shows what [builder] makes of the value, built when the value changes and
/// at no other time. It does not watch the clock.
class _Shows<T> extends StatelessComponent {
  _Shows(this.value, this.builder, {_Counts? counts})
    : counts = counts ?? _Counts();

  final _Value<T> value;
  final Component Function(T value) builder;
  final _Counts counts;

  @override
  Component build(BuildContext context) =>
      StateNotifierProvider<_Value<T>, T>.value(
        value: value,
        child: _ShowsValue<T>(builder, counts),
      );
}

class _ShowsValue<T> extends StatefulComponent {
  const _ShowsValue(this.builder, this.counts);

  final Component Function(T value) builder;
  final _Counts counts;

  @override
  State<_ShowsValue<T>> createState() => _ShowsValueState<T>();
}

class _ShowsValueState<T> extends State<_ShowsValue<T>> {
  @override
  void initState() {
    super.initState();
    component.counts.inits++;
  }

  @override
  void dispose() {
    component.counts.disposals++;
    super.dispose();
  }

  @override
  Component build(BuildContext context) =>
      component.builder(context.watch<T>());
}
