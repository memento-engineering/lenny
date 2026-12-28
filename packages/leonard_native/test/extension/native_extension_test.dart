import 'dart:async';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:leonard_contract/leonard_contract.dart';
import 'package:leonard_native/leonard_native.dart';
import 'package:test/test.dart';

/// A populated snapshot: a named Log in button, a named Email field, and an
/// ANONYMOUS field (no a11yId) carrying a synthesized positional xpath — the
/// load-bearing case for label -> positional-xpath resolution.
NativeSnapshot _populatedSnapshot() => const NativeSnapshot(
  platform: 'ios',
  nodes: <NativeNode>[
    NativeNode(
      id: 1,
      role: 'button',
      label: 'Log in',
      rect: <int>[156, 450, 246, 498],
      a11yId: 'Log in',
      xpath: "//XCUIElementTypeButton[@name='Log in']",
    ),
    NativeNode(
      id: 2,
      role: 'textfield',
      label: 'Email address',
      rect: <int>[40, 376, 362, 428],
      a11yId: 'Email address',
      xpath: "//XCUIElementTypeTextField[@name='Email address']",
    ),
    // Anonymous field: no a11yId, only a synthesized positional xpath.
    NativeNode(
      id: 3,
      role: 'textfield',
      label: 'Anonymous',
      rect: <int>[40, 500, 362, 552],
      xpath: '(//XCUIElementTypeTextField)[2]',
    ),
  ],
);

FakeNativeBackend _fake() =>
    FakeNativeBackend(snapshotPayload: _populatedSnapshot());

/// A tree over [ext], as a host keeps one.
ObservationTree _tree(NativeExtension ext) {
  final ObservationTree tree = ObservationTree(
    sources: <String, Component Function()>{'native': ext.buildPerception},
    log: printOnFailure,
  );
  addTearDown(tree.dispose);
  return tree;
}

Map<String, Object?> _fragment(NativeExtension ext) =>
    _tree(ext).read()['native']!;

Future<NativeExtension> _initialized(FakeNativeBackend fake) async {
  final NativeExtension ext = NativeExtension(fake);
  await ext.initialize(ExtensionContext(namespace: 'native'));
  return ext;
}

/// A backend whose [snapshot] waits while one is held.
class _HeldBackend extends FakeNativeBackend {
  _HeldBackend(NativeSnapshot first) : super(snapshotPayload: first);

  Completer<NativeSnapshot>? _held;
  final Completer<void> _asked = Completer<void>();

  /// Completes when a held [snapshot] has been asked for.
  Future<void> get asked => _asked.future;

  /// Has [snapshot] wait for the completer this returns.
  Completer<NativeSnapshot> hold() => _held = Completer<NativeSnapshot>();

  @override
  Future<NativeSnapshot> snapshot() {
    final Completer<NativeSnapshot>? held = _held;
    if (held == null) return super.snapshot();
    if (!_asked.isCompleted) _asked.complete();
    return held.future;
  }
}

/// The notifier that [ext] provides to its perception.
StateNotifier<NativeSnapshot?> _notifierOf(NativeExtension ext) {
  final TreeBinding binding = TreeBinding();
  addTearDown(binding.dispose);
  binding.attachRoot(
    Document(painter: ChangePainter(), child: ext.buildPerception()),
  );
  StateNotifier<NativeSnapshot?>? found;
  void visit(Element element) {
    if (element.component is NativePerception) {
      found = element.context.read<StateNotifier<NativeSnapshot?>>();
    }
    element.visitChildren(visit);
  }

  visit(binding.rootElement!);
  return found!;
}

void main() {
  test('tool manifest snapshot includes schemas and defaults', () async {
    final FakeNativeBackend fake = _fake();
    final NativeExtension ext = NativeExtension(fake);
    final LeonardTool swipe = ext.tools.firstWhere((t) => t.name == 'swipe');

    final ToolResult result = await swipe.call(<String, Object?>{
      'from': <int>[1, 2],
      'to': <int>[3, 4],
    });

    expect(result.ok, isTrue);
    final NativeSwipe gesture =
        fake.calls.singleWhere((c) => c.name == 'swipe').detail! as NativeSwipe;
    expect(
      <Map<String, Object?>>[
        for (final LeonardTool tool in ext.tools)
          <String, Object?>{
            'name': tool.name,
            'description': tool.description,
            'inputSchema': tool.inputSchema.raw,
            'defaults': tool.name == 'swipe'
                ? <String, Object?>{'duration_ms': gesture.durationMs}
                : <String, Object?>{},
          },
      ],
      <Map<String, Object?>>[
        <String, Object?>{
          'name': 'tap',
          'description':
              'Tap a native element. Resolve it by Android resource-id, a11y '
              'id, label, XPath, or '
              'rect (tried in that order; the winning tier is reported as '
              '`via`).',
          'inputSchema': <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'resource-id': <String, Object?>{
                'type': 'string',
                'description':
                    'Android resource-id (tier 1; skipped on iOS and macOS)',
              },
              'id': <String, Object?>{
                'type': 'string',
                'description':
                    'a11y identifier (Android tier 2; iOS/macOS tier 1)',
              },
              'label': <String, Object?>{
                'type': 'string',
                'description':
                    'visible label (Android tier 3; iOS/macOS tier 2)',
              },
              'xpath': <String, Object?>{
                'type': 'string',
                'description':
                    "XPath, e.g. //XCUIElementTypeTextField[@name='Email "
                    "address'] (Android tier 4; iOS/macOS tier 3)",
              },
              'rect': <String, Object?>{
                'type': 'array',
                'items': <String, Object?>{'type': 'integer'},
                'description':
                    '[l,t,r,b]; taps the center '
                    '(Android tier 5; iOS/macOS tier 4, last resort)',
              },
            },
            'additionalProperties': false,
          },
          'defaults': <String, Object?>{},
        },
        <String, Object?>{
          'name': 'enter_text',
          'description':
              'Clear and type text into a native field. Mobile backends '
              'dismiss the keyboard when supported. Returns the '
              'element-type-derived `masked` flag and '
              'the `readback` value (a secure field reads back masked bullets, '
              'never plaintext).',
          'inputSchema': <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'resource-id': <String, Object?>{
                'type': 'string',
                'description':
                    'Android resource-id (tier 1; skipped on iOS and macOS)',
              },
              'id': <String, Object?>{
                'type': 'string',
                'description':
                    'a11y identifier (Android tier 2; iOS/macOS tier 1)',
              },
              'label': <String, Object?>{
                'type': 'string',
                'description':
                    'visible label (Android tier 3; iOS/macOS tier 2)',
              },
              'xpath': <String, Object?>{
                'type': 'string',
                'description':
                    "XPath, e.g. //XCUIElementTypeTextField[@name='Email "
                    "address'] (Android tier 4; iOS/macOS tier 3)",
              },
              'rect': <String, Object?>{
                'type': 'array',
                'items': <String, Object?>{'type': 'integer'},
                'description':
                    '[l,t,r,b]; taps the center '
                    '(Android tier 5; iOS/macOS tier 4, last resort)',
              },
              'text': <String, Object?>{'type': 'string'},
            },
            'required': <String>['text'],
            'additionalProperties': false,
          },
          'defaults': <String, Object?>{},
        },
        <String, Object?>{
          'name': 'press',
          'description':
              'Issue a logical key press. Shared by iOS, Android, and macOS: '
              'enter/return/done. iOS and Android: consent_accept/alert_dismiss '
              '(consent_accept accepts the open system alert, e.g. the iOS '
              'sign-in consent; alert_dismiss dismisses it, e.g. the Save '
              'Password prompt; Android refuses both on a permission dialog). '
              'Android-only: back. An unrecognized key is a structured error.',
          'inputSchema': <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'key': <String, Object?>{'type': 'string'},
            },
            'required': <String>['key'],
            'additionalProperties': false,
          },
          'defaults': <String, Object?>{},
        },
        <String, Object?>{
          'name': 'swipe',
          'description':
              'Swipe from one point to another (each [x,y] ints). Optional '
              'duration_ms (default 300).',
          'inputSchema': <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'from': <String, Object?>{
                'type': 'array',
                'items': <String, Object?>{'type': 'integer'},
                'description': '[x,y] start point',
              },
              'to': <String, Object?>{
                'type': 'array',
                'items': <String, Object?>{'type': 'integer'},
                'description': '[x,y] end point',
              },
              'duration_ms': <String, Object?>{'type': 'integer'},
            },
            'required': <String>['from', 'to'],
            'additionalProperties': false,
          },
          'defaults': <String, Object?>{'duration_ms': 300},
        },
      ],
    );
  });

  test('the namespace is absent while there is nothing to show and present '
      'afterwards', () async {
    final NativeExtension ext = NativeExtension(_fake());
    final ObservationTree tree = _tree(ext);
    expect(tree.read(), isEmpty);

    await ext.initialize(ExtensionContext(namespace: 'native'));
    addTearDown(ext.dispose);

    expect(tree.read()['native'], containsPair('node_count', 3));
  });

  test(
    'fragment carries the canonical record schema (value + omit-empty)',
    () async {
      final NativeExtension ext = await _initialized(_fake());
      addTearDown(ext.dispose);

      final Map<String, Object?> data = _fragment(ext);
      expect(data['platform'], 'ios');
      expect(data['node_count'], 3);
      final List<Object?> elements = data['elements']! as List<Object?>;
      expect(elements, hasLength(3));

      final Map<String, Object?> button = (elements.first! as Map)
          .cast<String, Object?>();
      // id/role/rect always present; label present; identifier present (the
      // a11yId surfaced on the wire); value/state/actions/scroll omitted (empty).
      expect(button.keys.toList(), <String>[
        'id',
        'role',
        'rect',
        'label',
        'identifier',
      ]);
      expect(button['id'], 1);
      expect(button['role'], 'button');
      expect(button['rect'], <int>[156, 450, 246, 498]);
      expect(button['label'], 'Log in');
      expect(button['identifier'], 'Log in');
      expect(button.containsKey('value'), isFalse);
      expect(button.containsKey('state'), isFalse);
    },
  );

  test('fragment emits value when a node has one', () async {
    final FakeNativeBackend fake = FakeNativeBackend(
      snapshotPayload: const NativeSnapshot(
        platform: 'ios',
        nodes: <NativeNode>[
          NativeNode(
            id: 1,
            role: 'textfield',
            label: 'Email address',
            value: 'nonce@example.com',
            rect: <int>[40, 376, 362, 428],
          ),
        ],
      ),
    );
    final NativeExtension ext = await _initialized(fake);
    addTearDown(ext.dispose);

    final List<Object?> elements = _fragment(ext)['elements']! as List<Object?>;
    final Map<String, Object?> field = (elements.single! as Map)
        .cast<String, Object?>();
    expect(field['value'], 'nonce@example.com');
    // Canonical key order: value sits between label and (absent) state.
    expect(field.keys.toList(), <String>[
      'id',
      'role',
      'rect',
      'label',
      'value',
    ]);
  });

  test(
    'darwin fake keeps perception synchronous and drives all four tools',
    () async {
      final FakeNativeBackend fake = FakeNativeBackend(
        platform: 'darwin',
        snapshotPayload: const NativeSnapshot(
          platform: 'darwin',
          nodes: <NativeNode>[
            NativeNode(
              id: 1,
              role: 'button',
              label: 'Central',
              rect: <int>[20, 30, 120, 70],
              a11yId: 'central',
              xpath: "//XCUIElementTypeButton[@identifier='central']",
            ),
            NativeNode(
              id: 2,
              role: 'textfield',
              label: 'Endpoint',
              rect: <int>[20, 90, 300, 130],
              a11yId: 'endpoint',
            ),
          ],
        ),
      );
      final NativeExtension ext = await _initialized(fake);
      addTearDown(ext.dispose);

      final ObservationTree tree = _tree(ext);
      final int callsBeforeRead = fake.calls.length;
      final Map<String, Object?> initial = tree.read()['native']!;
      expect(fake.calls, hasLength(callsBeforeRead));
      expect(initial['platform'], 'darwin');
      expect(initial['node_count'], 2);
      expect(initial['elements'], <Map<String, Object?>>[
        <String, Object?>{
          'id': 1,
          'role': 'button',
          'rect': <int>[20, 30, 120, 70],
          'label': 'Central',
          'identifier': 'central',
        },
        <String, Object?>{
          'id': 2,
          'role': 'textfield',
          'rect': <int>[20, 90, 300, 130],
          'label': 'Endpoint',
          'identifier': 'endpoint',
        },
      ]);

      final Map<String, LeonardTool> tools = <String, LeonardTool>{
        for (final LeonardTool tool in ext.tools) tool.name: tool,
      };
      final ToolResult tap = await tools['tap']!.call(<String, Object?>{
        'resource-id': 'must-be-skipped',
        'id': 'central',
      });
      final ToolResult enterText = await tools['enter_text']!.call(
        <String, Object?>{'id': 'endpoint', 'text': 'http://localhost:8080'},
      );
      final ToolResult press = await tools['press']!.call(<String, Object?>{
        'key': 'return',
      });

      fake.snapshotPayload = const NativeSnapshot(
        platform: 'darwin',
        nodes: <NativeNode>[
          NativeNode(
            id: 1,
            role: 'text',
            label: 'Refreshed',
            rect: <int>[20, 30, 120, 70],
          ),
        ],
      );
      final ToolResult swipe = await tools['swipe']!.call(<String, Object?>{
        'from': <int>[40, 50],
        'to': <int>[60, 50],
        'duration_ms': 175,
      });

      expect(tap.ok, isTrue);
      expect((tap.value! as Map)['via'], 'a11y-id');
      expect(enterText.ok, isTrue);
      expect((enterText.value! as Map)['readback'], 'http://localhost:8080');
      expect((enterText.value! as Map)['masked'], isFalse);
      expect(
        press,
        isA<ToolResult>().having((ToolResult r) => r.ok, 'ok', true),
      );
      expect(swipe.ok, isTrue);

      final NativeTarget tapped =
          fake.calls.singleWhere((FakeNativeCall c) => c.name == 'tap').detail!
              as NativeTarget;
      expect(tapped.elementId, 'el-central');
      expect(tapped.via, 'a11y-id');
      final ({NativeTarget target, String text}) entered =
          fake.calls
                  .singleWhere((FakeNativeCall c) => c.name == 'enterText')
                  .detail!
              as ({NativeTarget target, String text});
      expect(entered.target.elementId, 'el-endpoint');
      expect(entered.text, 'http://localhost:8080');
      expect(
        fake.calls.singleWhere((FakeNativeCall c) => c.name == 'press').detail,
        'return',
      );
      final NativeSwipe gesture =
          fake.calls
                  .singleWhere((FakeNativeCall c) => c.name == 'swipe')
                  .detail!
              as NativeSwipe;
      expect(
        (
          gesture.fromX,
          gesture.fromY,
          gesture.toX,
          gesture.toY,
          gesture.durationMs,
        ),
        (40, 50, 60, 50, 175),
      );

      final Map<String, Object?> refreshed = tree.read()['native']!;
      expect(refreshed['platform'], 'darwin');
      expect(refreshed['node_count'], 1);
      expect(
        ((refreshed['elements']! as List).single as Map)['label'],
        'Refreshed',
      );
    },
  );

  test('selector chain resolves each tier with the right `via`', () async {
    final FakeNativeBackend fake = FakeNativeBackend(
      platform: 'android',
      snapshotPayload: _populatedSnapshot(),
    );
    final NativeExtension ext = await _initialized(fake);
    addTearDown(ext.dispose);

    final LeonardTool tap = ext.tools.firstWhere((t) => t.name == 'tap');

    final resource = await tap.call(<String, Object?>{
      'resource-id': "com.example:id/owner's_button",
      'id': 'must-not-win',
    });
    expect(resource.ok, isTrue);
    expect((resource.value! as Map)['via'], 'resource-id');

    // Android tier 2: a11y-id
    final res1 = await tap.call(<String, Object?>{'id': 'Log in'});
    expect(res1.ok, isTrue);
    expect((res1.value! as Map)['via'], 'a11y-id');

    // Android tier 4: xpath
    final res3 = await tap.call(<String, Object?>{
      'xpath': "//XCUIElementTypeTextField[@name='Email address']",
    });
    expect(res3.ok, isTrue);
    expect((res3.value! as Map)['via'], 'xpath');

    // Android tier 5: rect-center
    final res4 = await tap.call(<String, Object?>{
      'rect': <int>[40, 376, 362, 428],
    });
    expect(res4.ok, isTrue);
    expect((res4.value! as Map)['via'], 'rect-center');

    // The recorded targets show the resolved point for rect-center.
    final FakeNativeCall rectResolve = fake.calls.lastWhere(
      (c) =>
          c.name == 'resolve' &&
          (c.detail as NativeTarget?)?.via == 'rect-center',
    );
    final NativeTarget t = rectResolve.detail! as NativeTarget;
    expect(t.point, (x: 201, y: 402));
  });

  test('label tier resolves an anonymous node via a synthesized positional '
      'xpath', () async {
    final FakeNativeBackend fake = _fake();
    final NativeExtension ext = await _initialized(fake);
    addTearDown(ext.dispose);

    final LeonardTool tap = ext.tools.firstWhere((t) => t.name == 'tap');
    final res = await tap.call(<String, Object?>{'label': 'Anonymous'});
    expect(res.ok, isTrue);
    expect((res.value! as Map)['via'], 'label');

    final NativeTarget t =
        fake.calls.lastWhere((c) => c.name == 'tap').detail! as NativeTarget;
    expect(t.via, 'label');
    // Anonymous node (no a11yId) -> resolved through its positional xpath.
    expect(t.elementId, 'el-(//XCUIElementTypeTextField)[2]');
  });

  test('enter_text reports element-type-derived masked readback', () async {
    // Normal field: echoes typed text, masked:false.
    final FakeNativeBackend normal = _fake();
    final NativeExtension extN = await _initialized(normal);
    addTearDown(extN.dispose);
    final LeonardTool etN = extN.tools.firstWhere(
      (t) => t.name == 'enter_text',
    );
    final resN = await etN.call(<String, Object?>{
      'id': 'Email address',
      'text': 'nonce@example.com',
    });
    expect(resN.ok, isTrue);
    expect((resN.value! as Map)['readback'], 'nonce@example.com');
    expect((resN.value! as Map)['masked'], isFalse);

    // Secure field: masked bullets, masked:true, ≠ plaintext.
    final FakeNativeBackend secure = _fake()..secureFieldValue = 'hunter2';
    final NativeExtension extS = await _initialized(secure);
    addTearDown(extS.dispose);
    final LeonardTool etS = extS.tools.firstWhere(
      (t) => t.name == 'enter_text',
    );
    final resS = await etS.call(<String, Object?>{
      'id': 'Password',
      'text': 'hunter2',
    });
    expect(resS.ok, isTrue);
    final Map<String, Object?> secVal = (resS.value! as Map)
        .cast<String, Object?>();
    expect(secVal['masked'], isTrue);
    expect(secVal['readback'], isNotEmpty);
    expect(secVal['readback'], isNot('hunter2'));
  });

  test(
    'enter_text dismisses, re-resolves, and retries with a fresh target',
    () async {
      final FakeNativeBackend fake = _fake();
      final NativeExtension ext = await _initialized(fake);
      addTearDown(ext.dispose);
      fake.calls.clear();
      var resolveCount = 0;
      var writeCount = 0;
      fake.resolver = (NativeSelector selector, NativeSnapshot? cached) async {
        resolveCount++;
        return NativeTarget(
          elementId: resolveCount == 1 ? 'stale-E' : 'fresh-E',
          via: resolveCount == 1 ? 'stale-via' : 'fresh-via',
        );
      };
      fake.enterTextHandler = (NativeTarget target, String text) async {
        writeCount++;
        if (writeCount == 1) {
          throw NativeException(
            'original obstruction',
            code: NativeException.fieldObscuredCode,
          );
        }
        expect(target.elementId, 'fresh-E');
        return (readback: 'fresh readback', masked: false);
      };
      fake.pressHandler = (String key) async {
        expect(key, 'dismiss_overlay');
      };

      final LeonardTool tool = ext.tools.firstWhere(
        (t) => t.name == 'enter_text',
      );
      final result = await tool.call(<String, Object?>{
        'id': 'Email address',
        'text': 'hello',
      });

      expect(result.ok, isTrue);
      expect((result.value! as Map)['via'], 'fresh-via');
      expect((result.value! as Map)['readback'], 'fresh readback');
      expect(fake.calls.map((FakeNativeCall c) => c.name), <String>[
        'resolve',
        'enterText',
        'press',
        'snapshot',
        'resolve',
        'enterText',
        'snapshot',
      ]);
      final List<String?> writtenIds = fake.calls
          .where((FakeNativeCall c) => c.name == 'enterText')
          .map(
            (FakeNativeCall c) =>
                (c.detail! as ({NativeTarget target, String text}))
                    .target
                    .elementId,
          )
          .toList();
      expect(writtenIds, <String?>['stale-E', 'fresh-E']);
    },
  );

  group('enter_text obstruction recovery failures', () {
    Future<({FakeNativeBackend fake, LeonardTool tool, NativeExtension ext})>
    setup({
      required Future<({String readback, bool masked})> Function(
        NativeTarget target,
        String text,
      )
      write,
      Future<void> Function(String key)? press,
      Future<NativeTarget?> Function(
        NativeSelector selector,
        NativeSnapshot? cached,
      )?
      resolver,
    }) async {
      final FakeNativeBackend fake = _fake();
      final NativeExtension ext = await _initialized(fake);
      fake.calls.clear();
      fake.enterTextHandler = write;
      fake.pressHandler = press;
      if (resolver != null) fake.resolver = resolver;
      return (
        fake: fake,
        tool: ext.tools.firstWhere((t) => t.name == 'enter_text'),
        ext: ext,
      );
    }

    test('non-obstruction failure stays single-attempt', () async {
      final state = await setup(
        write: (NativeTarget target, String text) async =>
            throw NativeException('ordinary failure'),
      );
      addTearDown(state.ext.dispose);
      final result = await state.tool.call(<String, Object?>{
        'id': 'Email address',
        'text': 'hello',
      });
      expect(result.error, 'ordinary failure');
      expect(state.fake.calls.map((c) => c.name), <String>[
        'resolve',
        'enterText',
      ]);
    });

    test('dismiss failure preserves the original obstruction', () async {
      final state = await setup(
        write: (NativeTarget target, String text) async =>
            throw NativeException(
              'original obstruction',
              code: NativeException.fieldObscuredCode,
            ),
        press: (String key) async => throw NativeException('dismiss failed'),
      );
      addTearDown(state.ext.dispose);
      final result = await state.tool.call(<String, Object?>{
        'id': 'Email address',
        'text': 'hello',
      });
      expect(result.error, 'original obstruction');
      expect(state.fake.calls.map((c) => c.name), <String>[
        'resolve',
        'enterText',
        'press',
      ]);
    });

    test('missing fresh target stops after one recovery sequence', () async {
      var resolves = 0;
      final state = await setup(
        write: (NativeTarget target, String text) async =>
            throw NativeException(
              'original obstruction',
              code: NativeException.fieldObscuredCode,
            ),
        press: (String key) async {},
        resolver: (NativeSelector selector, NativeSnapshot? cached) async {
          resolves++;
          return resolves == 1
              ? const NativeTarget(elementId: 'stale-E', via: 'xpath')
              : null;
        },
      );
      addTearDown(state.ext.dispose);
      final result = await state.tool.call(<String, Object?>{
        'id': 'Email address',
        'text': 'hello',
      });
      expect(result.error, 'element disappeared after obstruction dismissal');
      expect(state.fake.calls.map((c) => c.name), <String>[
        'resolve',
        'enterText',
        'press',
        'snapshot',
        'resolve',
      ]);
    });

    test('retry failure is returned without recursive recovery', () async {
      var writes = 0;
      final state = await setup(
        write: (NativeTarget target, String text) async {
          writes++;
          throw NativeException(
            writes == 1 ? 'first obstruction' : 'second obstruction',
            code: NativeException.fieldObscuredCode,
          );
        },
        press: (String key) async {},
      );
      addTearDown(state.ext.dispose);
      final result = await state.tool.call(<String, Object?>{
        'id': 'Email address',
        'text': 'hello',
      });
      expect(result.error, 'second obstruction');
      expect(state.fake.calls.where((c) => c.name == 'press'), hasLength(1));
      expect(
        state.fake.calls.where((c) => c.name == 'enterText'),
        hasLength(2),
      );
    });
  });

  test('refresh-after-act reflects the post-tap snapshot; '
      'refreshNow is a no-op after dispose', () async {
    final FakeNativeBackend fake = _fake();
    final NativeExtension ext = await _initialized(fake);

    // After a tap, the fake's snapshot payload changes; refreshNow should
    // pull it so the next observation reflects the change.
    fake.snapshotPayload = const NativeSnapshot(
      platform: 'ios',
      nodes: <NativeNode>[
        NativeNode(
          id: 9,
          role: 'text',
          label: 'Tapped!',
          rect: <int>[0, 0, 1, 1],
        ),
      ],
    );
    final LeonardTool tap = ext.tools.firstWhere((t) => t.name == 'tap');
    await tap.call(<String, Object?>{'id': 'Log in'});

    final List<Object?> elements = _fragment(ext)['elements']! as List<Object?>;
    expect((elements.single! as Map)['label'], 'Tapped!');

    // Dispose, then refreshNow must NOT touch the backend or change the kept
    // snapshot.
    await ext.dispose();
    final int snapshotCallsBefore = fake.calls
        .where((c) => c.name == 'snapshot')
        .length;
    await ext.refreshNow();
    final int snapshotCallsAfter = fake.calls
        .where((c) => c.name == 'snapshot')
        .length;
    expect(snapshotCallsAfter, snapshotCallsBefore);
  });

  test('buildPerception puts NativePerception beneath the provider', () {
    final NativeExtension ext = NativeExtension(_fake());
    addTearDown(ext.dispose);

    expect(
      ext.buildPerception(),
      isA<
            StateNotifierProvider<
              StateNotifier<NativeSnapshot?>,
              NativeSnapshot?
            >
          >()
          .having(
            (
              StateNotifierProvider<
                StateNotifier<NativeSnapshot?>,
                NativeSnapshot?
              >
              provider,
            ) => provider.child,
            'child',
            isA<NativePerception>(),
          ),
    );
  });

  group('teardown', () {
    test('dispose disposes the notifier and drops a late refresh', () async {
      final NativeSnapshot first = _populatedSnapshot();
      final _HeldBackend fake = _HeldBackend(first);
      final NativeExtension ext = await _initialized(fake);
      final StateNotifier<NativeSnapshot?> notifier = _notifierOf(ext);
      expect(notifier.mounted, isTrue);

      final Completer<NativeSnapshot> held = fake.hold();
      final Future<void> refresh = ext.refreshNow();
      await ext.dispose();
      expect(notifier.mounted, isFalse);

      held.complete(
        const NativeSnapshot(platform: 'ios', nodes: <NativeNode>[]),
      );
      await expectLater(refresh, completes);
      // The only way to read a notifier that is disposed.
      // ignore: deprecated_member_use
      expect(notifier.debugState, same(first));
    });

    test('a second dispose is harmless', () async {
      final NativeExtension ext = await _initialized(_fake());
      await ext.dispose();
      await expectLater(ext.dispose(), completes);
    });

    test('a first snapshot that arrives after dispose is dropped', () async {
      final _HeldBackend fake = _HeldBackend(_populatedSnapshot());
      final NativeExtension ext = NativeExtension(fake);
      final Completer<NativeSnapshot> held = fake.hold();
      final Future<void> initialized = ext.initialize(
        ExtensionContext(namespace: 'native'),
      );
      await fake.asked;
      await ext.dispose();

      held.complete(_populatedSnapshot());
      await expectLater(initialized, completes);
    });

    test('a tool call after dispose is answered', () async {
      final NativeExtension ext = await _initialized(_fake());
      await ext.dispose();

      final LeonardTool tap = ext.tools.firstWhere((t) => t.name == 'tap');
      final ToolResult result = await tap.call(<String, Object?>{
        'id': 'Log in',
      });
      expect(result.ok, isTrue);
    });
  });

  test('a snapshot that arrives on watch() is shown at the next '
      'observation', () async {
    final FakeNativeBackend fake = _fake();
    final NativeExtension ext = await _initialized(fake);
    addTearDown(ext.dispose);

    final ObservationTree tree = _tree(ext);
    expect(tree.read()['native'], containsPair('node_count', 3));

    // No tool call and no refresh: the stream alone brings the new screen.
    fake.pushSnapshot(
      const NativeSnapshot(
        platform: 'ios',
        nodes: <NativeNode>[
          NativeNode(
            id: 1,
            role: 'text',
            label: 'Welcome',
            rect: <int>[0, 0, 1, 1],
          ),
        ],
      ),
    );
    await Future<void>.delayed(Duration.zero);

    final Map<String, Object?> shown = tree.read()['native']!;
    expect(shown['node_count'], 1);
    expect(
      ((shown['elements']! as List<Object?>).single! as Map)['label'],
      'Welcome',
    );
  });

  test('watch() resilience: a stream error does not crash the host and keeps '
      'the last-good snapshot', () async {
    final FakeNativeBackend fake = _fake();
    final NativeExtension ext = await _initialized(fake);
    addTearDown(ext.dispose);

    final ObservationTree tree = _tree(ext);
    expect(tree.read().keys, <String>['native']);

    // Push a transient error; the extension must survive and keep last-good.
    fake.pushError(StateError('transient /source poll failure'));
    await Future<void>.delayed(Duration.zero);

    final List<Object?> elements =
        tree.read()['native']!['elements']! as List<Object?>;
    expect(elements, hasLength(3));
  });

  test('structured errors, never throws', () async {
    final NativeExtension ext = await _initialized(_fake());
    addTearDown(ext.dispose);

    // enter_text without text.
    final LeonardTool et = ext.tools.firstWhere((t) => t.name == 'enter_text');
    final r1 = await et.call(<String, Object?>{'id': 'Email address'});
    expect(r1.ok, isFalse);
    expect(r1.error, isNotNull);

    // press without key.
    final LeonardTool press = ext.tools.firstWhere((t) => t.name == 'press');
    final r2 = await press.call(const <String, Object?>{});
    expect(r2.ok, isFalse);
    expect(r2.error, isNotNull);

    // press with an unknown key -> backend NativeException caught into ok:false.
    final r3 = await press.call(<String, Object?>{'key': 'bogus'});
    expect(r3.ok, isFalse);
    expect(r3.error, contains('unknown press key'));

    // swipe with a malformed array.
    final LeonardTool swipe = ext.tools.firstWhere((t) => t.name == 'swipe');
    final r4 = await swipe.call(<String, Object?>{
      'from': <int>[1],
      'to': <int>[2, 3],
    });
    expect(r4.ok, isFalse);
    expect(r4.error, isNotNull);

    // tap with an unresolvable selector.
    final LeonardTool tap = ext.tools.firstWhere((t) => t.name == 'tap');
    final r5 = await tap.call(const <String, Object?>{});
    expect(r5.ok, isFalse);
    expect(r5.error, isNotNull);
  });

  test('consent_accept press reaches the backend', () async {
    final FakeNativeBackend fake = _fake();
    final NativeExtension ext = await _initialized(fake);
    addTearDown(ext.dispose);

    final LeonardTool press = ext.tools.firstWhere((t) => t.name == 'press');
    final res = await press.call(<String, Object?>{'key': 'consent_accept'});
    expect(res.ok, isTrue);
    expect(
      fake.calls.any((c) => c.name == 'press' && c.detail == 'consent_accept'),
      isTrue,
    );
  });

  // AC2 (m5): `native.press` exposes `alert_dismiss` end to end — the tool
  // forwards the key to backend.press and returns ToolResult(ok:true,
  // value:{'key':'alert_dismiss'}) on success; the description mentions it.
  test('alert_dismiss press forwards to the backend (ok + key echo)', () async {
    final FakeNativeBackend fake = _fake();
    final NativeExtension ext = await _initialized(fake);
    addTearDown(ext.dispose);

    final LeonardTool press = ext.tools.firstWhere((t) => t.name == 'press');
    final res = await press.call(<String, Object?>{'key': 'alert_dismiss'});
    expect(res.ok, isTrue);
    expect((res.value! as Map)['key'], 'alert_dismiss');
    expect(
      fake.calls.any((c) => c.name == 'press' && c.detail == 'alert_dismiss'),
      isTrue,
    );
  });
}
