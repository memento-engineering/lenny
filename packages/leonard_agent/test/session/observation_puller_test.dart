import 'dart:async';
import 'dart:convert';

import 'package:leonard_agent/leonard_agent.dart';
import 'package:leonard_agent/src/session/observation_puller.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';

class _FakeVmService extends VmService {
  _FakeVmService(this._handler) : super(const Stream<dynamic>.empty(), (_) {});

  final Future<Response> Function(
    String method,
    String? isolateId,
    Map<String, dynamic>? args,
  )
  _handler;

  int callCount = 0;
  String? lastMethod;
  Map<String, dynamic>? lastArgs;

  @override
  Future<Response> callServiceExtension(
    String method, {
    String? isolateId,
    Map<String, dynamic>? args,
  }) {
    callCount++;
    lastMethod = method;
    lastArgs = args;
    return _handler(method, isolateId, args);
  }

  @override
  Future<void> dispose() async {}
}

Response _resp(Map<String, dynamic> json) {
  final Response r = Response();
  r.json = json;
  return r;
}

Map<String, dynamic> _bundle() => <String, dynamic>{
  'document': <String, dynamic>{
    'core': <String, dynamic>{
      'semantics': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 1,
          'role': 'button',
          'rect': <int>[0, 0, 10, 10],
        },
      ],
      'route_layers': <Object>[
        <String, dynamic>{'node': 1, 'name': 'Home'},
      ],
      'errors': const <Object>[],
    },
    'router': <String, dynamic>{'path': '/home'},
  },
  'stability': <String, dynamic>{
    'policy': 'action_relative',
    'terminated_by': 'idle',
    'duration_ms': 33,
    'framework_busy': <String, dynamic>{'anyBusy': false},
    'extensions_busy': const <Object>[],
  },
};

Map<String, dynamic> _envelope() => <String, dynamic>{
  'type': 'Observation',
  'value': _bundle(),
};

/// The wire bundle with [semantics], [layers] and [extensions] put in.
Map<String, dynamic> _wholeBundle({
  required List<Map<String, dynamic>> semantics,
  required Map<String, dynamic> extensions,
  List<Map<String, dynamic>> layers = const <Map<String, dynamic>>[],
}) => <String, dynamic>{
  ..._bundle(),
  'document': <String, dynamic>{
    'core': <String, dynamic>{
      'semantics': semantics,
      'route_layers': layers,
      'errors': const <Object>[],
    },
    ...extensions,
  },
};

/// 400 records of about 160 bytes each, about twice the core budget.
List<Map<String, dynamic>> _manyRecords() => <Map<String, dynamic>>[
  for (int i = 0; i < 400; i++)
    <String, dynamic>{
      'id': i,
      'role': 'text',
      'label': 'record $i ${'x' * 85}',
      'rect': <int>[0, i, 100, i + 1],
    },
];

/// Answers from a list of replies, in order, and records the arguments of each
/// call. A reply is the `value` of an envelope, or an [Exception] to throw.
class _ScriptedHost {
  _ScriptedHost(List<Object> replies) : _replies = List<Object>.of(replies);

  final List<Object> _replies;

  /// The arguments of each call.
  final List<Map<String, dynamic>> calls = <Map<String, dynamic>>[];

  late final ObservationPuller puller = ObservationPuller(
    VmServiceClient.forTest(
      _FakeVmService((_, __, Map<String, dynamic>? args) async {
        calls.add(<String, dynamic>{...?args});
        final Object reply = _replies.removeAt(0);
        if (reply is Exception) throw reply;
        return _resp(<String, dynamic>{'type': 'Observation', 'value': reply});
      }),
      'iso-1',
    ),
  )..namespaces = <String>['core', 'router', 'dio'];

  /// The `since` of each call, null for one that has no such member.
  List<Object?> get sinces => <Object?>[
    for (final Map<String, dynamic> call in calls)
      call.containsKey('since') ? '${call['since']}' : null,
  ];
}

/// A whole reply that names [revision]. [document] is that of [_bundle] when
/// none is given.
Map<String, dynamic> _whole(
  String revision, {
  Map<String, dynamic>? document,
}) => <String, dynamic>{
  ..._bundle(),
  'revision': revision,
  'document': ?document,
};

/// A reply that holds [changes] from [base] to [revision].
Map<String, dynamic> _changes(
  String revision, {
  required String base,
  Object? changes = const <Object>[],
}) => <String, dynamic>{
  'revision': revision,
  'base': base,
  'changes': changes,
  'stability': _bundle()['stability'],
};

/// The change of the router of [_bundle] to [path].
List<Map<String, dynamic>> _goTo(String path) => <Map<String, dynamic>>[
  <String, dynamic>{'op': 'replace', 'path': '/router/path', 'value': path},
];

/// The path [observation] shows for the router.
Object? _pathOf(Observation observation) =>
    observation.extensions['router']?.data['path'];

void main() {
  group('ObservationPuller.pull', () {
    test(
      'issues one call to get_stable_observation with the policy arg',
      () async {
        final _FakeVmService fake = _FakeVmService(
          (String method, String? iso, Map<String, dynamic>? args) async =>
              _resp(_envelope()),
        );
        final VmServiceClient client = VmServiceClient.forTest(fake, 'iso-1');
        final ObservationPuller puller = ObservationPuller(client);

        final Observation obs = await puller.pull();

        expect(fake.callCount, equals(1));
        expect(
          fake.lastMethod,
          equals('ext.leonard.core.get_stable_observation'),
        );
        expect(fake.lastArgs, containsPair('policy', 'action-relative'));
        expect(obs.core.nodes.keys, equals(<int>{1}));
        expect(obs.core.routeLayers, const <RouteLayer>[
          RouteLayer(node: 1, name: 'Home'),
        ]);
        expect(
          obs.extensions['router']!.data,
          equals(<String, dynamic>{'path': '/home'}),
        );
        expect(obs.stability.terminatedBy, equals('idle'));
      },
    );

    test('threads non-default policy onto the wire', () async {
      final _FakeVmService fake = _FakeVmService(
        (_, __, ___) async => _resp(_envelope()),
      );
      final VmServiceClient client = VmServiceClient.forTest(fake, 'iso-1');
      final ObservationPuller puller = ObservationPuller(client);

      await puller.pull(policy: StabilityPolicy.boundedStability);
      expect(fake.lastArgs, containsPair('policy', 'bounded-stability'));

      await puller.pull(policy: StabilityPolicy.quietFrame);
      expect(fake.lastArgs, containsPair('policy', 'quiet-frame'));
    });

    test(
      'StabilityPolicy.wireName matches the binding kebab-case contract',
      () {
        expect(
          StabilityPolicy.actionRelative.wireName,
          equals('action-relative'),
        );
        expect(StabilityPolicy.quietFrame.wireName, equals('quiet-frame'));
        expect(
          StabilityPolicy.boundedStability.wireName,
          equals('bounded-stability'),
        );
      },
    );

    test(
      'unwraps {type, value} envelope when the binding wraps the bundle',
      () async {
        final _FakeVmService fake = _FakeVmService(
          (_, __, ___) async => _resp(_envelope()),
        );
        final VmServiceClient client = VmServiceClient.forTest(fake, 'iso-1');
        final ObservationPuller puller = ObservationPuller(client);

        final Observation obs = await puller.pull();
        expect(obs.core.nodes.keys, equals(<int>{1}));
        expect(obs.extensions.keys, equals(<String>{'router'}));
      },
    );

    test('accepts a DWDS response type when value contains core', () async {
      final _FakeVmService fake = _FakeVmService(
        (_, __, ___) async =>
            _resp(<String, dynamic>{'type': 'Response', 'value': _bundle()}),
      );
      final ObservationPuller puller = ObservationPuller(
        VmServiceClient.forTest(fake, 'iso-1'),
      );

      final Observation obs = await puller.pull();

      expect(obs.core.nodes.keys, equals(<int>{1}));
      expect(obs.extensions.keys, equals(<String>{'router'}));
    });

    test('accepts a tools-only host envelope', () async {
      final _FakeVmService fake = _FakeVmService(
        (_, __, ___) async => _resp(<String, dynamic>{
          'type': 'Observation',
          'value': <String, dynamic>{
            'document': <String, dynamic>{
              'tmux': <String, dynamic>{'pane': 'main'},
            },
          },
        }),
      );
      final ObservationPuller puller = ObservationPuller(
        VmServiceClient.forTest(fake, 'iso-1'),
      );

      final Observation obs = await puller.pull();

      expect(obs.core.nodes, isEmpty);
      expect(obs.extensions['tmux']?.data, <String, dynamic>{'pane': 'main'});
    });

    test('never sends the core budget', () async {
      final _FakeVmService fake = _FakeVmService(
        (_, __, ___) async => _resp(_envelope()),
      );
      final ObservationPuller puller = ObservationPuller(
        VmServiceClient.forTest(fake, 'iso-1'),
      );

      await puller.pull(coreBudgetBytes: 131072);
      expect(fake.lastArgs, isNot(contains('coreBudgetBytes')));

      await puller.pull();
      expect(fake.lastArgs, isNot(contains('coreBudgetBytes')));
    });

    test('cuts a whole reply to its budgets before it is typed', () async {
      final Map<String, dynamic> small = <String, dynamic>{'n': 1};
      final Map<String, dynamic> big = <String, dynamic>{'v': 'x' * 2000};
      final _FakeVmService fake = _FakeVmService(
        (_, __, ___) async => _resp(<String, dynamic>{
          'type': 'Observation',
          'value': _wholeBundle(
            semantics: _manyRecords(),
            layers: <Map<String, dynamic>>[
              <String, dynamic>{'node': 0, 'name': 'Home'},
              <String, dynamic>{'node': 399, 'name': 'Alert'},
            ],
            extensions: <String, dynamic>{'big': big, 'small': small},
          ),
        }),
      );
      final ObservationPuller puller = ObservationPuller(
        VmServiceClient.forTest(fake, 'iso-1'),
      )..namespaces = <String>['core', 'big', 'small'];

      final Observation obs = await puller.pull();

      expect(obs.core.nodes.keys, containsAll(<int>[0, 399]));
      expect(obs.core.nodes.keys, isNot(contains(398)));
      expect(obs.core.routeLayers, const <RouteLayer>[
        RouteLayer(node: 0, name: 'Home'),
        RouteLayer(node: 399, name: 'Alert'),
      ]);
      expect(obs.extensions['big']!.data, <String, dynamic>{
        '_truncated': true,
        'originalBytes': utf8.encode(jsonEncode(big)).length,
        // Three namespaces share 2,048 bytes.
        'budgetBytes': 682,
      });
      expect(obs.extensions['small']!.data, small);
    });

    test('types a reply with no core whole', () async {
      final Map<String, dynamic> fragment = <String, dynamic>{
        'pane': 'x' * 200000,
      };
      final _FakeVmService fake = _FakeVmService(
        (_, __, ___) async => _resp(<String, dynamic>{
          'type': 'Observation',
          'value': <String, dynamic>{
            'document': <String, dynamic>{'tmux': fragment},
          },
        }),
      );
      final ObservationPuller puller = ObservationPuller(
        VmServiceClient.forTest(fake, 'iso-1'),
      )..namespaces = <String>['tmux'];

      final Observation obs = await puller.pull();

      expect(obs.extensions['tmux']!.data, fragment);
    });

    test('rejects an envelope-less response with isolate and keys', () async {
      final _FakeVmService fake = _FakeVmService(
        (_, __, ___) async => _resp(<String, dynamic>{
          'type': 'Observation',
          'error': 'missing value',
        }),
      );
      final VmServiceClient client = VmServiceClient.forTest(
        fake,
        'panel-isolate',
      );
      final ObservationPuller puller = ObservationPuller(client);

      await expectLater(
        puller.pull(),
        throwsA(
          isA<ObservationEnvelopeError>()
              .having(
                (ObservationEnvelopeError error) => error.isolateId,
                'isolateId',
                'panel-isolate',
              )
              .having(
                (ObservationEnvelopeError error) => error.topLevelKeys,
                'topLevelKeys',
                <String>['error', 'type'],
              ),
        ),
      );
    });

    test('a reply with no document map is refused', () async {
      for (final Map<String, dynamic> value in <Map<String, dynamic>>[
        // The form of protocol version 2.
        <String, dynamic>{
          'semantics': <Object>[],
          'route_layers': <Object>[],
          'errors': <Object>[],
          'extensions': <String, dynamic>{
            'router': <String, dynamic>{'path': '/home'},
          },
        },
        <String, dynamic>{},
        <String, dynamic>{'document': <Object>[]},
      ]) {
        final _FakeVmService fake = _FakeVmService(
          (_, __, ___) async =>
              _resp(<String, dynamic>{'type': 'Observation', 'value': value}),
        );
        final ObservationPuller puller = ObservationPuller(
          VmServiceClient.forTest(fake, 'panel-isolate'),
        );

        await expectLater(
          puller.pull(),
          throwsA(
            isA<ObservationEnvelopeError>().having(
              (ObservationEnvelopeError error) => error.toString(),
              'text',
              contains('document'),
            ),
          ),
          reason: 'value: $value',
        );
      }
    });

    test(
      'a reply filed by namespace types to what the flat reply gave',
      () async {
        final _FakeVmService fake = _FakeVmService(
          (_, __, ___) async => _resp(<String, dynamic>{
            'type': 'Observation',
            'value': <String, dynamic>{
              'document': <String, dynamic>{
                'core': <String, dynamic>{
                  'semantics': <Object>[
                    <String, dynamic>{
                      'id': 1,
                      'role': 'button',
                      'label': 'OK',
                      'actions': <String>['tap'],
                      'rect': <int>[0, 0, 100, 50],
                    },
                    <String, dynamic>{
                      'id': 2,
                      'role': 'textfield',
                      'label': 'Email',
                      'identifier': 'email',
                      'value': 'a@b.c',
                      'state': <String>['focused'],
                      'rect': <int>[0, 60, 100, 80],
                    },
                  ],
                  'route_layers': <Object>[
                    <String, dynamic>{'node': 1, 'name': 'Home'},
                  ],
                  'errors': <Object>[
                    <String, dynamic>{
                      'seq': 7,
                      'message': 'boom',
                      'frames': <String>['#0  main'],
                      'wallClockOffsetMs': 123,
                    },
                  ],
                },
                'router': <String, dynamic>{'path': '/home'},
                'big': <String, dynamic>{'v': 'x' * 2000},
              },
              'stability': <String, dynamic>{
                'policy': 'action-relative',
                'terminated_by': 'route_change',
                'duration_ms': 42,
                'settled': true,
                'framework_busy': <String, dynamic>{'anyBusy': false},
                'extensions_busy': <Object>[
                  <String, dynamic>{
                    'namespace': 'big',
                    'reason': 'loading',
                    'est_ms': 5,
                  },
                ],
              },
              'screenshot_png_b64': 'iVBORw0KGgo=',
            },
          }),
        );
        final ObservationPuller puller = ObservationPuller(
          VmServiceClient.forTest(fake, 'iso-1'),
        )..namespaces = <String>['core', 'router', 'big'];

        final Observation obs = await puller.pull();

        // What the puller gave for the same screen in the flat reply of
        // protocol version 2, recorded before that form was dropped.
        expect(obs.toJson(), <String, dynamic>{
          'core': <String, dynamic>{
            'routeLayers': <Object>[
              <String, dynamic>{'node': 1, 'name': 'Home'},
            ],
            'nodes': <String, dynamic>{
              '1': <String, dynamic>{
                'id': 1,
                'role': 'button',
                'label': 'OK',
                'actions': <String>['tap'],
                'rect': <int>[0, 0, 100, 50],
              },
              '2': <String, dynamic>{
                'id': 2,
                'role': 'textfield',
                'label': 'Email',
                'identifier': 'email',
                'value': 'a@b.c',
                'state': <String>['focused'],
                'rect': <int>[0, 60, 100, 80],
              },
            },
            'errors': <Object>[
              <String, dynamic>{
                'seq': 7,
                'message': 'boom',
                'frames': <String>['#0  main'],
                'wallClockOffsetMs': 123,
              },
            ],
          },
          'extensions': <String, dynamic>{
            'big': <String, dynamic>{
              'namespace': 'big',
              'data': <String, dynamic>{
                '_truncated': true,
                'budgetBytes': 682,
                'originalBytes': 2008,
              },
              'delta_friendly': false,
            },
            'router': <String, dynamic>{
              'namespace': 'router',
              'data': <String, dynamic>{'path': '/home'},
              'delta_friendly': false,
            },
          },
          'stability': <String, dynamic>{
            'policy': 'action-relative',
            'terminated_by': 'route_change',
            'duration_ms': 42,
            'settled': true,
            'framework_busy': <String, dynamic>{'anyBusy': false},
            'extensions_busy': <Object>[
              <String, dynamic>{
                'namespace': 'big',
                'reason': 'loading',
                'est_ms': 5,
              },
            ],
          },
          'screenshot_png_b64': 'iVBORw0KGgo=',
        });
      },
    );
  });

  group('ObservationPuller.pullRaw', () {
    test('pullRaw returns the reply as the app sent it', () async {
      Map<String, dynamic> reply() => <String, dynamic>{
        'type': 'Observation',
        'value': _wholeBundle(
          semantics: _manyRecords(),
          extensions: <String, dynamic>{
            'big': <String, dynamic>{'v': 'x' * 2000},
          },
        ),
      };
      final _FakeVmService fake = _FakeVmService(
        (_, __, ___) async => _resp(reply()),
      );
      final ObservationPuller puller = ObservationPuller(
        VmServiceClient.forTest(fake, 'iso-1'),
      )..namespaces = <String>['core', 'big'];

      final Map<String, dynamic> raw = await puller.pullRaw();

      expect(raw, reply());
      expect(jsonEncode(raw), isNot(contains('_truncated')));
      expect(fake.lastArgs, <String, dynamic>{'policy': 'action-relative'});
    });
  });

  group('ObservationPuller revisions', () {
    test('names the revision of the last reply in since', () async {
      final _ScriptedHost host = _ScriptedHost(<Object>[
        _whole('r-1'),
        _changes('r-2', base: 'r-1', changes: _goTo('/a')),
        _changes('r-3', base: 'r-2', changes: _goTo('/b')),
      ]);

      expect(_pathOf(await host.puller.pull()), '/home');
      expect(_pathOf(await host.puller.pull()), '/a');
      expect(_pathOf(await host.puller.pull()), '/b');

      expect(host.calls, <Map<String, dynamic>>[
        <String, dynamic>{'policy': 'action-relative'},
        <String, dynamic>{'policy': 'action-relative', 'since': 'r-1'},
        <String, dynamic>{'policy': 'action-relative', 'since': 'r-2'},
      ]);
    });

    test('types changes as the whole reply of the same screen', () async {
      Map<String, dynamic> record(int id, String label) => <String, dynamic>{
        'id': id,
        'role': 'text',
        'label': label,
        'rect': <int>[0, id, 10, id + 1],
      };
      final Map<String, dynamic> before = <String, dynamic>{
        'core': <String, dynamic>{
          'semantics': <Object>[
            record(1, 'one'),
            record(2, 'two'),
            record(3, 'three'),
          ],
          'route_layers': <Object>[
            <String, dynamic>{'node': 1, 'name': 'Home'},
          ],
          'errors': <Object>[],
        },
        'router': <String, dynamic>{
          'path': '/home',
          'stack': <Object>['/', '/home'],
          'old': true,
        },
      };
      final Map<String, dynamic> after = <String, dynamic>{
        'core': <String, dynamic>{
          'semantics': <Object>[
            record(3, 'three'),
            record(1, 'uno'),
            record(4, 'four'),
          ],
          'route_layers': <Object>[
            <String, dynamic>{'node': 1, 'name': 'Home'},
          ],
          'errors': <Object>[],
        },
        'router': <String, dynamic>{
          'path': '/a',
          'stack': <Object>['/', '/home', '/a'],
          'was': true,
        },
        'dio': <String, dynamic>{
          'requests': <Object>[
            <String, dynamic>{'url': '/x'},
          ],
        },
      };
      final Map<String, dynamic> besides = <String, dynamic>{
        'stability': <String, dynamic>{
          'policy': 'action-relative',
          'terminated_by': 'route_change',
          'duration_ms': 77,
          'settled': true,
          'framework_busy': <String, dynamic>{'anyBusy': false},
          'extensions_busy': <Object>[],
        },
        'screenshot_png_b64': 'c2Vjb25k',
      };
      final _ScriptedHost host = _ScriptedHost(<Object>[
        <String, dynamic>{
          ..._whole('r-1', document: before),
          'screenshot_png_b64': 'Zmlyc3Q=',
        },
        <String, dynamic>{
          ..._changes(
            'r-2',
            base: 'r-1',
            changes: <Object>[
              <String, dynamic>{
                'op': 'replace',
                'path': '/core/semantics/0/label',
                'value': 'uno',
              },
              <String, dynamic>{'op': 'remove', 'path': '/core/semantics/1'},
              <String, dynamic>{
                'op': 'move',
                'from': '/core/semantics/1',
                'path': '/core/semantics/0',
              },
              <String, dynamic>{
                'op': 'add',
                'path': '/core/semantics/2',
                'value': record(4, 'four'),
              },
              ..._goTo('/a'),
              <String, dynamic>{
                'op': 'add',
                'path': '/router/stack/2',
                'value': '/a',
              },
              <String, dynamic>{
                'op': 'move',
                'from': '/router/old',
                'path': '/router/was',
              },
              <String, dynamic>{
                'op': 'add',
                'path': '/dio',
                'value': after['dio'],
              },
            ],
          ),
          ...besides,
        },
        <String, dynamic>{..._changes('r-2', base: 'r-2'), ...besides},
      ]);
      final _ScriptedHost wholeHost = _ScriptedHost(<Object>[
        <String, dynamic>{..._whole('r-2', document: after), ...besides},
      ]);
      final Observation whole = await wholeHost.puller.pull();

      final Observation first = await host.puller.pull();
      expect(first.stability.durationMs, 33);
      expect(first.screenshot, 'Zmlyc3Q=');

      final Observation patched = await host.puller.pull();
      expect(patched, whole);
      expect(jsonEncode(patched.toJson()), jsonEncode(whole.toJson()));
      expect(patched.stability.durationMs, 77);
      expect(patched.stability.terminatedBy, 'route_change');
      expect(patched.screenshot, 'c2Vjb25k');

      // Nothing changed, and the revision is that of the reply before.
      final Observation same = await host.puller.pull();
      expect(same, whole);
      expect(jsonEncode(same.toJson()), jsonEncode(whole.toJson()));
      expect(host.sinces, <Object?>[null, 'r-1', 'r-2']);
    });

    test('names the same revision after a call that threw', () async {
      final _ScriptedHost host = _ScriptedHost(<Object>[
        _whole('r-1'),
        Exception('the reply was lost'),
        _changes('r-3', base: 'r-1', changes: _goTo('/a')),
      ]);

      await host.puller.pull();
      await expectLater(host.puller.pull(), throwsException);
      expect(_pathOf(await host.puller.pull()), '/a');

      expect(host.sinces, <Object?>[null, 'r-1', 'r-1']);
    });

    /// Pulls once, then again with [unusable] as the reply, and expects one
    /// more call for the whole.
    Future<void> expectAsksOnceMore(Map<String, dynamic> unusable) async {
      final _ScriptedHost host = _ScriptedHost(<Object>[
        _whole('r-1'),
        unusable,
        _whole(
          'r-9',
          document: <String, dynamic>{
            'router': <String, dynamic>{'path': '/whole'},
          },
        ),
        _changes('r-10', base: 'r-9', changes: _goTo('/next')),
      ]);

      await host.puller.pull(policy: StabilityPolicy.quietFrame);
      final Observation observation = await host.puller.pull(
        policy: StabilityPolicy.quietFrame,
      );

      expect(_pathOf(observation), '/whole', reason: '$unusable');
      expect(observation.core.nodes, isEmpty);
      expect(host.calls, <Map<String, dynamic>>[
        <String, dynamic>{'policy': 'quiet-frame'},
        <String, dynamic>{'policy': 'quiet-frame', 'since': 'r-1'},
        <String, dynamic>{'policy': 'quiet-frame'},
      ], reason: '$unusable');

      expect(_pathOf(await host.puller.pull()), '/next');
      expect(host.sinces, <Object?>[null, 'r-1', null, 'r-9']);
    }

    test(
      'asks once more with no since when the base is not what it sent',
      () => expectAsksOnceMore(
        _changes('r-3', base: 'r-2', changes: _goTo('/a')),
      ),
    );

    test(
      'asks once more with no since when the patch does not apply',
      () async {
        for (final Object? changes in <Object?>[
          <Object>[
            // Only the last of the two leads nowhere.
            ..._goTo('/a'),
            <String, dynamic>{'op': 'remove', 'path': '/absent'},
          ],
          <Object>[
            <String, dynamic>{'op': 'replace', 'path': '', 'value': 1},
          ],
          <String, dynamic>{'op': 'remove', 'path': '/router'},
          null,
        ]) {
          await expectAsksOnceMore(
            _changes('r-2', base: 'r-1', changes: changes),
          );
        }
      },
    );

    test('throws when the second reply cannot be used either', () async {
      final Matcher throwsEnvelopeError = throwsA(
        isA<ObservationEnvelopeError>()
            .having(
              (ObservationEnvelopeError e) => e.isolateId,
              'isolateId',
              'iso-1',
            )
            .having(
              (ObservationEnvelopeError e) => e.topLevelKeys,
              'topLevelKeys',
              <String>['type', 'value'],
            ),
      );
      final Map<String, dynamic> unusable = _changes('r-3', base: 'r-2');
      for (final Map<String, dynamic> second in <Map<String, dynamic>>[
        // Its base is the revision the puller held before it asked again.
        _changes('r-3', base: 'r-1', changes: _goTo('/a')),
        <String, dynamic>{'revision': 'r-3'},
      ]) {
        final _ScriptedHost host = _ScriptedHost(<Object>[
          _whole('r-1'),
          unusable,
          second,
          _whole('r-4'),
        ]);
        await host.puller.pull();
        await expectLater(host.puller.pull(), throwsEnvelopeError);
        expect(host.sinces, <Object?>[null, 'r-1', null]);

        await host.puller.pull();
        expect(host.sinces, <Object?>[null, 'r-1', null, null]);
      }

      // A puller that named nothing has nothing to apply changes to.
      final _ScriptedHost recovering = _ScriptedHost(<Object>[
        unusable,
        _whole('r-1'),
      ]);
      expect(_pathOf(await recovering.puller.pull()), '/home');
      expect(recovering.sinces, <Object?>[null, null]);

      final _ScriptedHost broken = _ScriptedHost(<Object>[unusable, unusable]);
      await expectLater(broken.puller.pull(), throwsEnvelopeError);
      expect(broken.sinces, <Object?>[null, null]);
    });

    test('pullRaw sends no since and leaves what pull holds', () async {
      final Map<String, dynamic> probed = _whole(
        'r-2',
        document: <String, dynamic>{'tmux': <String, dynamic>{}},
      );
      final _ScriptedHost host = _ScriptedHost(<Object>[
        _whole('r-1'),
        probed,
        _changes('r-3', base: 'r-1', changes: _goTo('/a')),
      ]);

      await host.puller.pull();
      final Map<String, dynamic> raw = await host.puller.pullRaw(
        policy: StabilityPolicy.quietFrame,
      );
      final Observation observation = await host.puller.pull();

      expect(raw, <String, dynamic>{'type': 'Observation', 'value': probed});
      expect(host.calls[1], <String, dynamic>{'policy': 'quiet-frame'});
      expect(host.sinces, <Object?>[null, null, 'r-1']);
      expect(_pathOf(observation), '/a');
      expect(observation.core.nodes.keys, <int>[1]);
    });

    test('holds a document over the budget whole and types it cut', () async {
      final _ScriptedHost host = _ScriptedHost(<Object>[
        <String, dynamic>{
          ..._wholeBundle(
            semantics: _manyRecords(),
            extensions: <String, dynamic>{},
          ),
          'revision': 'r-1',
        },
        _changes(
          'r-2',
          base: 'r-1',
          changes: <Object>[
            <String, dynamic>{
              'op': 'replace',
              'path': '/core/semantics/398/label',
              'value': 'changed',
            },
          ],
        ),
      ]);

      final Observation cut = await host.puller.pull();
      expect(cut.core.nodes, isNotEmpty);
      expect(cut.core.nodes.keys, isNot(contains(398)));

      final Observation whole = await host.puller.pull(
        coreBudgetBytes: 1 << 20,
      );
      expect(whole.core.nodes, hasLength(400));
      expect(whole.core.nodes[398]!.label, 'changed');
      // No third call, which would have hidden a patch that did not apply.
      expect(host.sinces, <Object?>[null, 'r-1']);
    });

    test('applies changes to the document its own request named when pulls '
        'overlap', () async {
      final List<Object?> sinces = <Object?>[];
      final List<Completer<Response>> replies = <Completer<Response>>[];
      final ObservationPuller puller = ObservationPuller(
        VmServiceClient.forTest(
          _FakeVmService((_, __, Map<String, dynamic>? args) {
            sinces.add(args!['since']);
            replies.add(Completer<Response>());
            return replies.last.future;
          }),
          'iso-1',
        ),
      );
      void reply(int call, Map<String, dynamic> value) =>
          replies[call].complete(_resp(<String, dynamic>{'value': value}));

      final Future<Observation> first = puller.pull();
      reply(0, _whole('r-1'));
      await first;

      final Future<Observation> earlier = puller.pull();
      final Future<Observation> later = puller.pull();
      expect(sinces, <Object?>[null, 'r-1', 'r-1']);

      reply(
        2,
        _changes(
          'r-3',
          base: 'r-1',
          changes: <Object>[
            <String, dynamic>{'op': 'remove', 'path': '/router'},
          ],
        ),
      );
      expect((await later).extensions, isEmpty);

      // Held is now a document with no router, where this would not apply.
      reply(1, _changes('r-2', base: 'r-1', changes: _goTo('/a')));
      expect(_pathOf(await earlier), '/a');
      expect(replies, hasLength(3));

      final Future<Observation> next = puller.pull();
      expect(sinces.last, 'r-2');
      reply(3, _changes('r-4', base: 'r-2'));
      expect(_pathOf(await next), '/a');
    });

    test(
      'leaves an earlier observation unchanged when changes arrive',
      () async {
        final _ScriptedHost host = _ScriptedHost(<Object>[
          _whole(
            'r-1',
            document: <String, dynamic>{
              'router': <String, dynamic>{
                'path': '/home',
                'stack': <Object>[
                  <String, dynamic>{'name': '/'},
                ],
              },
            },
          ),
          _changes(
            'r-2',
            base: 'r-1',
            changes: <Object>[
              <String, dynamic>{
                'op': 'replace',
                'path': '/router/stack/0/name',
                'value': '/a',
              },
              <String, dynamic>{
                'op': 'add',
                'path': '/router/stack/-',
                'value': <String, dynamic>{'name': '/b'},
              },
            ],
          ),
        ]);

        final Observation first = await host.puller.pull();
        final String before = jsonEncode(first.toJson());
        final Observation second = await host.puller.pull();

        expect(second.extensions['router']!.data['stack'], <Object>[
          <String, dynamic>{'name': '/a'},
          <String, dynamic>{'name': '/b'},
        ]);
        expect(jsonEncode(first.toJson()), before);
      },
    );

    test('holds a document that no caller can change through an '
        'observation', () async {
      final _ScriptedHost host = _ScriptedHost(<Object>[
        _whole(
          'r-1',
          document: <String, dynamic>{
            'router': <String, dynamic>{
              'path': '/home',
              'stack': <Object>[
                <String, dynamic>{'name': '/'},
              ],
            },
          },
        ),
        _changes('r-2', base: 'r-1', changes: _goTo('/a')),
        _changes('r-3', base: 'r-2', changes: _goTo('/b')),
      ]);

      // The first observation comes from a whole reply, the second from
      // changes. An edit of either stays in that one observation.
      for (final String path in <String>['/home', '/a', '/b']) {
        final Observation observation = await host.puller.pull();
        final List<dynamic> stack =
            observation.extensions['router']!.data['stack'] as List<dynamic>;
        expect(_pathOf(observation), path);
        expect(stack, <Object>[
          <String, dynamic>{'name': '/'},
        ], reason: path);

        (stack.single as Map<String, dynamic>)['name'] = 'edited';
        stack.add('edited');
      }
      expect(host.sinces, <Object?>[null, 'r-1', 'r-2']);
    });

    test('throws at once for a reply with neither member and keeps what it '
        'holds', () async {
      final _ScriptedHost host = _ScriptedHost(<Object>[
        _whole('r-1'),
        <String, dynamic>{'revision': 'r-2'},
        _changes('r-3', base: 'r-1', changes: _goTo('/a')),
      ]);

      await host.puller.pull();
      await expectLater(
        host.puller.pull(),
        throwsA(isA<ObservationEnvelopeError>()),
      );
      expect(host.sinces, <Object?>[null, 'r-1']);

      expect(_pathOf(await host.puller.pull()), '/a');
      expect(host.sinces, <Object?>[null, 'r-1', 'r-1']);
    });

    test('holds nothing after the second call of a pull threw', () async {
      final _ScriptedHost host = _ScriptedHost(<Object>[
        _whole('r-1'),
        _changes('r-3', base: 'r-2'),
        Exception('the reply was lost'),
        _whole('r-4'),
      ]);

      await host.puller.pull();
      await expectLater(host.puller.pull(), throwsException);
      expect(host.sinces, <Object?>[null, 'r-1', null]);

      expect(_pathOf(await host.puller.pull()), '/home');
      expect(host.sinces, <Object?>[null, 'r-1', null, null]);
    });

    test('sends no since after a reply that names no revision', () async {
      final _ScriptedHost host = _ScriptedHost(<Object>[
        _bundle(),
        _whole('r-1'),
        _bundle(),
        <String, dynamic>{..._bundle(), 'revision': 7},
        _bundle(),
      ]);

      for (int i = 0; i < 5; i++) {
        expect(_pathOf(await host.puller.pull()), '/home');
      }

      // The third call names the one revision that was held. The reply to it
      // names none, and the older one is not kept.
      expect(host.sinces, <Object?>[null, null, 'r-1', null, null]);
    });
  });
}
