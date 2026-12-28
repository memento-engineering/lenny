/// AC10 — observe(policy) applies one policy to ALL hosts and joins on all;
/// observeWithDiff advances the single merged baseline (m3).
library;

import 'dart:convert';

import 'package:leonard_agent/leonard_agent.dart';
import 'package:test/test.dart';

import '../support/multi_host_fakes.dart';

void main() {
  test(
    'a host of protocol version 2 stops a two-host session and is named',
    () async {
      final MultiHostSession session = MultiHostSession.forTest(
        <VmServiceClient>[
          clientOver(
            RecordingVmService(
              extensions: <Map<String, dynamic>>[
                ext('core', <String>['tap']),
              ],
            ),
          ),
          clientOver(
            RecordingVmService(
              contractVersion: '2',
              extensions: <Map<String, dynamic>>[
                ext('native', <String>['tap']),
              ],
            ),
          ),
        ],
      );

      await expectLater(
        session.start('goal', const LeonardConfig()),
        throwsA(
          isA<ProtocolVersionError>()
              .having((ProtocolVersionError e) => e.host, 'host', 'host1')
              .having(
                (ProtocolVersionError e) => '$e',
                'text',
                allOf(
                  contains('host1'),
                  contains('version 2'),
                  contains('version 3'),
                ),
              ),
        ),
      );
      expect(() => session.handshake, throwsStateError);
    },
  );

  group('observe joins on all hosts (AC10)', () {
    test('one policy reaches both hosts; merged reflects both; slow host '
        'gates the turn', () async {
      final RecordingVmService fast = RecordingVmService(
        extensions: <Map<String, dynamic>>[
          ext('core', <String>['tap']),
        ],
        observation: <String, dynamic>{
          'document': <String, dynamic>{
            'router': <String, dynamic>{'route': '/home'},
          },
        },
      );
      final RecordingVmService slow = RecordingVmService(
        extensions: <Map<String, dynamic>>[
          ext('native', <String>['tap']),
        ],
        observeDelay: const Duration(milliseconds: 80),
        observation: <String, dynamic>{
          'document': <String, dynamic>{
            'native': <String, dynamic>{
              'fields': <String>['Email'],
            },
          },
        },
      );
      final MultiHostSession session = MultiHostSession.forTest(
        <VmServiceClient>[clientOver(fast), clientOver(slow)],
      );
      await session.start('goal', const LeonardConfig(coreBudgetBytes: 65536));

      final Stopwatch sw = Stopwatch()..start();
      final Observation merged = await session.observe(
        policy: StabilityPolicy.boundedStability,
      );
      sw.stop();

      // The merged observation reflects BOTH hosts' fragments.
      expect(merged.extensions.keys, containsAll(<String>['router', 'native']));

      // Both hosts got the SAME policy.
      RecordedCall obsCall(RecordingVmService vm) => vm.calls.firstWhere(
        (RecordedCall c) =>
            c.method == 'ext.leonard.core.get_stable_observation',
      );
      expect(obsCall(fast).args!['policy'], equals('bounded-stability'));
      expect(obsCall(slow).args!['policy'], equals('bounded-stability'));
      expect(obsCall(fast).args, isNot(contains('coreBudgetBytes')));
      expect(obsCall(slow).args, isNot(contains('coreBudgetBytes')));

      // The slow host gated the turn (join-on-all, not first-wins).
      expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(70));
    });

    test('each host is cut with its own namespaces before the merge', () async {
      final Map<String, dynamic> fragment = <String, dynamic>{'v': 'x' * 700};
      final RecordingVmService first = RecordingVmService(
        extensions: <Map<String, dynamic>>[
          for (final String ns in <String>['core', 'a', 'b', 'c'])
            ext(ns, <String>['tap']),
        ],
        observation: <String, dynamic>{
          'document': <String, dynamic>{
            'core': <String, dynamic>{'semantics': <Object>[]},
            'a': fragment,
          },
        },
      );
      final RecordingVmService second = RecordingVmService(
        extensions: <Map<String, dynamic>>[
          ext('native', <String>['tap']),
        ],
        observation: <String, dynamic>{
          'document': <String, dynamic>{
            'core': <String, dynamic>{'semantics': <Object>[]},
            'native': fragment,
          },
        },
      );
      final MultiHostSession session = MultiHostSession.forTest(
        <VmServiceClient>[clientOver(first), clientOver(second)],
      );
      await session.start('goal', const LeonardConfig());

      final Observation merged = await session.observe();

      // Four namespaces share 2,048 bytes on the first host and one has 1,024
      // on the second. Over all five names each share would be 409 bytes.
      final Object a = merged.extensions['a']!.data;
      expect(a, containsPair('_truncated', true));
      expect(a, containsPair('budgetBytes', 512));
      expect(merged.extensions['native']!.data, fragment);
    });

    test('a raised core budget types a large reply whole', () async {
      final Map<String, dynamic> large = <String, dynamic>{
        'document': <String, dynamic>{
          'core': <String, dynamic>{
            'semantics': <Map<String, dynamic>>[
              for (int i = 0; i < 700; i++)
                <String, dynamic>{
                  'id': i,
                  'role': 'text',
                  'label': 'record $i ${'x' * 90}',
                  'rect': <int>[0, i, 100, i + 1],
                },
            ],
          },
        },
      };
      expect(
        utf8.encode(jsonEncode(large)).length,
        inInclusiveRange(100000, 131072),
      );
      Future<Observation> observeWith(LeonardConfig config) async {
        final RecordingVmService screen = RecordingVmService(
          extensions: <Map<String, dynamic>>[
            ext('core', <String>['tap']),
          ],
          observation: large,
        );
        final RecordingVmService native = RecordingVmService(
          extensions: <Map<String, dynamic>>[
            ext('native', <String>['tap']),
          ],
          observation: <String, dynamic>{
            'document': <String, dynamic>{
              'native': <String, dynamic>{
                'fields': <String>['Email'],
              },
            },
          },
        );
        final MultiHostSession session = MultiHostSession.forTest(
          <VmServiceClient>[clientOver(screen), clientOver(native)],
        );
        await session.start('goal', config);
        return session.observe();
      }

      final Observation raised = await observeWith(
        const LeonardConfig(coreBudgetBytes: 131072),
      );
      expect(raised.core.nodes, hasLength(700));

      // The same reply loses nodes under the default budget, so the setting is
      // what kept them.
      final Observation byDefault = await observeWith(const LeonardConfig());
      expect(byDefault.core.nodes, isNotEmpty);
      expect(byDefault.core.nodes.length, lessThan(700));
    });

    test('observeWithDiff advances the single merged baseline', () async {
      final RecordingVmService a = RecordingVmService(
        extensions: <Map<String, dynamic>>[
          ext('core', <String>['tap']),
        ],
        observation: <String, dynamic>{
          'document': <String, dynamic>{
            'router': <String, dynamic>{'route': '/home'},
          },
        },
      );
      final RecordingVmService b = RecordingVmService(
        extensions: <Map<String, dynamic>>[
          ext('native', <String>['tap']),
        ],
        observation: <String, dynamic>{
          'document': <String, dynamic>{
            'native': <String, dynamic>{
              'fields': <String>['Email'],
            },
          },
        },
      );
      final MultiHostSession session = MultiHostSession.forTest(
        <VmServiceClient>[clientOver(a), clientOver(b)],
      );
      await session.start('goal', const LeonardConfig());

      // First diff is against the empty baseline → both fragments are ADDED.
      final ({Observation observation, ObservationDiff diff}) first =
          await session.observeWithDiff();
      expect(
        first.diff.extensions.keys,
        containsAll(<String>['router', 'native']),
      );
      expect(first.diff.extensions['router'], isA<ExtensionDiffAdded>());
      expect(first.diff.extensions['native'], isA<ExtensionDiffAdded>());

      // Both hosts now show other data. Each fragment diffs opaque, and a
      // `previous` that holds the FIRST observation's data proves the single
      // merged baseline advanced after the first observeWithDiff.
      a.observation['document'] = <String, dynamic>{
        'router': <String, dynamic>{'route': '/settings'},
      };
      b.observation['document'] = <String, dynamic>{
        'native': <String, dynamic>{
          'fields': <String>['Password'],
        },
      };
      final ({Observation observation, ObservationDiff diff}) second =
          await session.observeWithDiff();
      expect(second.diff.extensions['router'], isA<ExtensionDiffOpaque>());
      expect(second.diff.extensions['native'], isA<ExtensionDiffOpaque>());
      final ExtensionDiffOpaque router =
          second.diff.extensions['router']! as ExtensionDiffOpaque;
      expect(router.previous, equals(<String, dynamic>{'route': '/home'}));
      expect(router.current, equals(<String, dynamic>{'route': '/settings'}));
      final ExtensionDiffOpaque native =
          second.diff.extensions['native']! as ExtensionDiffOpaque;
      expect(
        native.previous,
        equals(<String, dynamic>{
          'fields': <String>['Email'],
        }),
      );
      expect(
        native.current,
        equals(<String, dynamic>{
          'fields': <String>['Password'],
        }),
      );
    });

    test('each request names the revision of its own host', () async {
      final RecordingVmService a = RecordingVmService(
        extensions: <Map<String, dynamic>>[
          ext('core', <String>['tap']),
        ],
        observation: <String, dynamic>{
          'revision': 'aaaa-1',
          'document': <String, dynamic>{
            'router': <String, dynamic>{'route': '/home'},
          },
        },
      );
      final RecordingVmService b = RecordingVmService(
        extensions: <Map<String, dynamic>>[
          ext('native', <String>['tap']),
        ],
        observation: <String, dynamic>{
          'revision': 'bbbb-4',
          'document': <String, dynamic>{
            'native': <String, dynamic>{
              'fields': <String>['Email'],
            },
          },
        },
      );
      // From now on [vm] answers with the changes from [base] to [revision].
      void sendChanges(
        RecordingVmService vm,
        String revision, {
        required String base,
        required List<Object> changes,
      }) => vm.observation
        ..clear()
        ..addAll(<String, dynamic>{
          'revision': revision,
          'base': base,
          'changes': changes,
        });
      List<Object> goTo(String route) => <Object>[
        <String, dynamic>{
          'op': 'replace',
          'path': '/router/route',
          'value': route,
        },
      ];
      // The arguments of each observation request to [vm].
      List<Object?> requests(RecordingVmService vm) => <Object?>[
        for (final RecordedCall c in vm.calls)
          if (c.method == 'ext.leonard.core.get_stable_observation') c.args,
      ];
      Map<String, dynamic> request([String? since]) => <String, dynamic>{
        'policy': 'action-relative',
        'since': ?since,
      };
      final MultiHostSession session = MultiHostSession.forTest(
        <VmServiceClient>[clientOver(a), clientOver(b)],
      );
      await session.start('goal', const LeonardConfig());
      Future<void> expectShows(String route) async {
        final Observation merged = await session.observe();
        expect(merged.extensions['router']!.data, <String, dynamic>{
          'route': route,
        });
        expect(merged.extensions['native']!.data, <String, dynamic>{
          'fields': <String>['Email'],
        });
      }

      await expectShows('/home');

      sendChanges(a, 'aaaa-2', base: 'aaaa-1', changes: goTo('/settings'));
      sendChanges(b, 'bbbb-4', base: 'bbbb-4', changes: <Object>[]);
      await expectShows('/settings');

      sendChanges(a, 'aaaa-3', base: 'aaaa-2', changes: goTo('/about'));
      await expectShows('/about');

      expect(requests(a), <Object>[
        request(),
        request('aaaa-1'),
        request('aaaa-2'),
      ]);
      expect(requests(b), <Object>[
        request(),
        request('bbbb-4'),
        request('bbbb-4'),
      ]);
    });
  });
}
