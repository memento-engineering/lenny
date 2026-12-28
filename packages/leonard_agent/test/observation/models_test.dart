import 'dart:convert';

import 'package:leonard_agent/leonard_agent.dart';
import 'package:test/test.dart';

void main() {
  group('Observation.empty', () {
    test('has zero-content prior fields', () {
      final Observation o = Observation.empty();
      expect(o.core.routeLayers, isEmpty);
      expect(o.core.nodes, isEmpty);
      expect(o.core.errors, isEmpty);
      expect(o.extensions, isEmpty);
      expect(o.stability.policy, equals(''));
      expect(o.stability.durationMs, equals(0));
    });

    test('two empty instances are equal', () {
      expect(Observation.empty(), equals(Observation.empty()));
    });
  });

  group('SemanticsNode scroll extent', () {
    test('tryFromJson parses scroll {pos,min,max} and toJson re-emits it', () {
      final SemanticsNode? n = SemanticsNode.tryFromJson(<String, dynamic>{
        'id': 5,
        'role': 'text',
        'rect': <int>[0, 0, 1206, 2352],
        'actions': <String>['scroll_up', 'scroll_down'],
        'scroll': <String, dynamic>{'pos': 900, 'min': 0, 'max': 4400},
      });
      expect(n, isNotNull);
      expect(n!.scroll, <String, int>{'pos': 900, 'min': 0, 'max': 4400});
      // The renderer serializes via toJson — scroll must survive so the
      // model actually sees it.
      expect(n.toJson()['scroll'], <String, int>{
        'pos': 900,
        'min': 0,
        'max': 4400,
      });
    });

    test('non-scrollable node has null scroll and toJson omits the key', () {
      final SemanticsNode n = SemanticsNode.tryFromJson(<String, dynamic>{
        'id': 1,
        'role': 'button',
        'rect': <int>[0, 0, 100, 50],
      })!;
      expect(n.scroll, isNull);
      expect(n.toJson().containsKey('scroll'), isFalse);
    });

    test('scroll participates in equality', () {
      Map<String, dynamic> wire(int pos) => <String, dynamic>{
        'id': 5,
        'role': 'text',
        'rect': <int>[0, 0, 10, 10],
        'scroll': <String, dynamic>{'pos': pos, 'max': 4400},
      };
      expect(
        SemanticsNode.tryFromJson(wire(900)),
        equals(SemanticsNode.tryFromJson(wire(900))),
      );
      expect(
        SemanticsNode.tryFromJson(wire(900)),
        isNot(equals(SemanticsNode.tryFromJson(wire(1200)))),
      );
    });
  });

  group('SemanticsNode identifier', () {
    test('tryFromJson parses identifier and toJson re-emits it', () {
      final SemanticsNode? n = SemanticsNode.tryFromJson(<String, dynamic>{
        'id': 7,
        'role': 'button',
        'label': 'Submit',
        'identifier': 'submit_btn',
        'rect': <int>[0, 0, 100, 50],
      });
      expect(n, isNotNull);
      expect(n!.identifier, 'submit_btn');
      // Must survive the toJson round-trip — that re-serialization is what the
      // brain actually reads (prompt/diff/trajectory), not the raw wire record.
      expect(n.toJson()['identifier'], 'submit_btn');
      // label still rides alongside — addressing vs. inference, both present.
      expect(n.toJson()['label'], 'Submit');
    });

    test('absent identifier defaults to empty and toJson omits the key', () {
      final SemanticsNode n = SemanticsNode.tryFromJson(<String, dynamic>{
        'id': 1,
        'role': 'button',
        'label': 'OK',
        'rect': <int>[0, 0, 100, 50],
      })!;
      expect(n.identifier, '');
      expect(n.toJson().containsKey('identifier'), isFalse);
    });

    test('identifier participates in equality', () {
      Map<String, dynamic> wire(String id) => <String, dynamic>{
        'id': 5,
        'role': 'button',
        'label': 'same label',
        'identifier': id,
        'rect': <int>[0, 0, 10, 10],
      };
      expect(
        SemanticsNode.tryFromJson(wire('a')),
        equals(SemanticsNode.tryFromJson(wire('a'))),
      );
      // Two nodes with identical labels but different identifiers are distinct.
      expect(
        SemanticsNode.tryFromJson(wire('a')),
        isNot(equals(SemanticsNode.tryFromJson(wire('b')))),
      );
    });
  });

  group('SemanticsNode hint', () {
    test('tryFromJson parses hint and toJson re-emits it', () {
      final SemanticsNode? n = SemanticsNode.tryFromJson(<String, dynamic>{
        'id': 7,
        'role': 'button',
        'label': 'Save',
        'hint': 'Save the document',
        'rect': <int>[0, 0, 100, 40],
      });
      expect(n, isNotNull);
      expect(n!.hint, 'Save the document');
      // The renderer serializes via toJson — hint must survive so the model
      // actually sees the tooltip that rides beside the label.
      expect(n.toJson()['hint'], 'Save the document');
    });

    test('absent hint defaults to empty and toJson omits the key', () {
      final SemanticsNode? n = SemanticsNode.tryFromJson(<String, dynamic>{
        'id': 8,
        'role': 'text',
        'label': 'Plain',
        'rect': <int>[0, 0, 10, 10],
      });
      expect(n, isNotNull);
      expect(n!.hint, '');
      expect(n.toJson().containsKey('hint'), isFalse);
    });

    test('hint participates in equality', () {
      SemanticsNode node(String hint) => SemanticsNode(
        id: 9,
        role: 'button',
        label: 'Save',
        hint: hint,
        state: const <String>[],
        actions: const <String>['tap'],
        rect: const <int>[0, 0, 100, 40],
      );
      expect(node('a'), equals(node('a')));
      expect(node('a'), isNot(equals(node('b'))));
    });
  });

  group('SemanticsNode value', () {
    test('tryFromJson parses value and toJson re-emits it', () {
      final SemanticsNode? n = SemanticsNode.tryFromJson(<String, dynamic>{
        'id': 3,
        'role': 'textfield',
        'label': 'Email',
        'value': 'nonce@example.com',
        'rect': <int>[0, 0, 100, 50],
      });
      expect(n, isNotNull);
      expect(n!.value, 'nonce@example.com');
      // Must survive toJson — the re-serialization is what the brain reads, so
      // a Flutter text field's contents are visible (not just via screenshot).
      expect(n.toJson()['value'], 'nonce@example.com');
    });

    test('absent value defaults to empty and toJson omits the key', () {
      final SemanticsNode n = SemanticsNode.tryFromJson(<String, dynamic>{
        'id': 1,
        'role': 'button',
        'label': 'OK',
        'rect': <int>[0, 0, 100, 50],
      })!;
      expect(n.value, '');
      expect(n.toJson().containsKey('value'), isFalse);
    });

    test('value participates in equality (a field filling in is a change)', () {
      Map<String, dynamic> wire(String v) => <String, dynamic>{
        'id': 5,
        'role': 'textfield',
        'rect': <int>[0, 0, 10, 10],
        'value': v,
      };
      expect(
        SemanticsNode.tryFromJson(wire('')),
        isNot(equals(SemanticsNode.tryFromJson(wire('typed')))),
      );
    });
  });

  group('Observation.fromJson', () {
    test('fromJson reads what toJson wrote and passes over a top-level wire '
        'member', () {
      final Observation original = Observation.fromWire(<String, dynamic>{
        'document': <String, dynamic>{
          'core': <String, dynamic>{
            'semantics': <Object>[
              <String, dynamic>{
                'id': 1,
                'role': 'textfield',
                'label': 'Email',
                'identifier': 'email',
                'value': 'a@b.c',
                'state': <String>['focused'],
                'actions': <String>['tap'],
                'rect': <int>[0, 0, 100, 50],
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
        },
        'stability': <String, dynamic>{
          'policy': 'action_relative',
          'terminated_by': 'idle',
          'duration_ms': 42,
          'settled': true,
          'framework_busy': <String, dynamic>{'anyBusy': false},
          'extensions_busy': <Object>[
            <String, dynamic>{'namespace': 'router'},
          ],
        },
        'screenshot_png_b64': 'AAAA',
      });
      Map<String, dynamic> written() =>
          jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>;

      expect(Observation.fromJson(written()), equals(original));
      const Map<String, dynamic> wire = <String, dynamic>{
        'semantics': <Object>[
          <String, dynamic>{
            'id': 9,
            'role': 'button',
            'rect': <int>[0, 0, 1, 1],
          },
        ],
        'route_layers': <Object>[
          <String, dynamic>{'node': 9, 'name': 'Other'},
        ],
        'errors': <Object>[
          <String, dynamic>{'seq': 9, 'message': 'other'},
        ],
      };
      expect(
        Observation.fromJson(<String, dynamic>{...written(), ...wire}),
        equals(original),
      );
      expect(Observation.fromJson(wire), equals(Observation.empty()));
    });

    test('absent top-level keys yield empty fields', () {
      final Observation o = Observation.fromJson(const <String, dynamic>{});
      expect(o, equals(Observation.empty()));
    });

    test('extension fragment honours bare delta_friendly flag', () {
      final Observation o = Observation.fromJson(<String, dynamic>{
        'extensions': <String, dynamic>{
          'router': <String, dynamic>{'path': '/x', '_delta_friendly': true},
        },
      });
      expect(o.extensions['router']!.deltaFriendly, isTrue);
      // Flag should still be visible inside `data` — we don't strip it,
      // but we treat it as a control marker for diff selection.
      expect(o.extensions['router']!.data['path'], equals('/x'));
    });

    test('extension fragment supports envelope shape', () {
      final Observation o = Observation.fromJson(<String, dynamic>{
        'extensions': <String, dynamic>{
          'router': <String, dynamic>{
            'namespace': 'router',
            'data': <String, dynamic>{'path': '/x'},
            'delta_friendly': true,
          },
        },
      });
      expect(o.extensions['router']!.deltaFriendly, isTrue);
      expect(
        o.extensions['router']!.data,
        equals(<String, dynamic>{'path': '/x'}),
      );
    });

    test('malformed nodes are skipped, not thrown', () {
      final Observation o = Observation.fromJson(<String, dynamic>{
        'core': <String, dynamic>{
          'nodes': <Object>[
            <String, dynamic>{
              'id': 1,
              'role': 'button',
              'rect': <int>[0, 0, 1, 1],
            },
            // Missing rect.
            <String, dynamic>{'id': 2, 'role': 'text'},
            // Wrong types.
            'nope',
          ],
        },
      });
      expect(o.core.nodes.keys, equals(<int>{1}));
    });
  });

  group('Observation.fromWire', () {
    test('types every part of a full reply', () {
      final Observation o = Observation.fromWire(<String, dynamic>{
        'document': <String, dynamic>{
          'core': <String, dynamic>{
            'semantics': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 1,
                'role': 'button',
                'label': 'OK',
                'rect': <int>[0, 0, 100, 50],
              },
              <String, dynamic>{
                'id': 2,
                'role': 'text',
                'rect': <int>[0, 60, 100, 80],
              },
            ],
            'route_layers': <Object?>[
              <String, Object?>{'node': 1, 'name': 'Home'},
            ],
            'errors': <Map<String, dynamic>>[
              <String, dynamic>{
                'seq': 7,
                'message': 'boom',
                'frames': <String>['#0  main'],
                'wallClockOffsetMs': 123,
              },
            ],
          },
          'router': <String, dynamic>{'path': '/home'},
        },
        'stability': <String, dynamic>{
          'policy': 'action_relative',
          'terminated_by': 'idle',
          'duration_ms': 42,
          'settled': false,
          'framework_busy': <String, dynamic>{'anyBusy': false},
          'extensions_busy': const <Object>[],
        },
        'screenshot_png_b64': 'AAAA',
      });

      expect(o.core.nodes.keys, equals(<int>{1, 2}));
      expect(o.core.nodes[1]!.label, equals('OK'));
      expect(o.core.nodes[1]!.rect, equals(<int>[0, 0, 100, 50]));
      expect(o.core.routeLayers, const <RouteLayer>[
        RouteLayer(node: 1, name: 'Home'),
      ]);
      expect(o.core.errors.single.message, equals('boom'));
      expect(o.extensions.keys, <String>['router']);
      expect(o.extensions['router']!.namespace, equals('router'));
      expect(
        o.extensions['router']!.data,
        equals(<String, dynamic>{'path': '/home'}),
      );
      expect(o.extensions['router']!.deltaFriendly, isFalse);
      expect(o.stability.policy, equals('action_relative'));
      expect(o.stability.terminatedBy, equals('idle'));
      expect(o.stability.durationMs, equals(42));
      expect(o.stability.settled, isFalse);
      expect(o.screenshot, 'AAAA');
    });

    test('a reply with no core has an empty core', () {
      final Observation o = Observation.fromWire(<String, dynamic>{
        'document': <String, dynamic>{
          'tmux': <String, dynamic>{'pane': 'main'},
        },
      });
      expect(o.core, CoreFragment.empty);
      expect(o.extensions['tmux']!.data, <String, dynamic>{'pane': 'main'});
      expect(o.stability, StabilityMetadata.empty);
      expect(o.screenshot, isNull);
    });

    test('a missing or malformed part is empty, and nothing throws', () {
      for (final Map<String, dynamic> value in <Map<String, dynamic>>[
        <String, dynamic>{},
        <String, dynamic>{'document': <Object>[]},
        <String, dynamic>{'document': <String, dynamic>{}},
        <String, dynamic>{
          'document': <String, dynamic>{'core': 'none'},
        },
        <String, dynamic>{
          'document': <String, dynamic>{
            'core': <String, dynamic>{
              'semantics': 'none',
              'route_layers': 1,
              'errors': <String, dynamic>{},
            },
          },
          'stability': 'none',
          'screenshot_png_b64': 42,
        },
      ]) {
        expect(
          Observation.fromWire(value),
          Observation.empty(),
          reason: '$value',
        );
      }
    });

    test('a malformed record is passed over and the rest is kept', () {
      final Observation o = Observation.fromWire(<String, dynamic>{
        'document': <String, dynamic>{
          'core': <String, dynamic>{
            'semantics': <Object>[
              <String, dynamic>{
                'id': 1,
                'role': 'button',
                'rect': <int>[0, 0, 1, 1],
              },
              // Missing rect.
              <String, dynamic>{'id': 2, 'role': 'text'},
              // Wrong type.
              'nope',
            ],
            'route_layers': <Object?>[
              <String, Object?>{'node': 4, 'name': null},
              <String, Object?>{'node': 7, 'name': 'inbox'},
              <String, Object?>{'name': 'no node'},
              'not a map',
            ],
            'errors': <Object>[
              'nope',
              <String, dynamic>{'seq': 1, 'message': 'boom'},
            ],
          },
          'text': 'no map',
          'router': <String, dynamic>{'path': '/x'},
        },
      });
      expect(o.core.nodes.keys, equals(<int>{1}));
      expect(o.core.routeLayers, const <RouteLayer>[
        RouteLayer(node: 4),
        RouteLayer(node: 7, name: 'inbox'),
      ]);
      expect(o.core.errors.single.message, 'boom');
      expect(o.extensions['text']!.data, isEmpty);
      expect(o.extensions['router']!.data, <String, dynamic>{'path': '/x'});
    });

    test('an extension fragment is read in both of its shapes', () {
      final Observation o = Observation.fromWire(<String, dynamic>{
        'document': <String, dynamic>{
          'bare': <String, dynamic>{'path': '/x', '_delta_friendly': true},
          'envelope': <String, dynamic>{
            'namespace': 'envelope',
            'data': <String, dynamic>{'path': '/x'},
            'delta_friendly': true,
          },
        },
      });
      expect(o.extensions['bare']!.deltaFriendly, isTrue);
      // The flag stays visible inside `data`: it marks how the fragment is
      // diffed.
      expect(o.extensions['bare']!.data, <String, dynamic>{
        'path': '/x',
        '_delta_friendly': true,
      });
      expect(o.extensions['envelope']!.deltaFriendly, isTrue);
      expect(o.extensions['envelope']!.data, <String, dynamic>{'path': '/x'});
    });
  });

  group('StabilityMetadata settled (lenny-r1k2x)', () {
    test('parses true and false, re-emits them, and joins equality', () {
      for (final bool v in <bool>[true, false]) {
        final StabilityMetadata m = StabilityMetadata.fromJson(
          <String, dynamic>{'terminated_by': 'route_change', 'settled': v},
        );
        expect(m.settled, v);
        expect(m.toJson()['settled'], v);
      }
      expect(
        StabilityMetadata.fromJson(<String, dynamic>{'settled': true}),
        isNot(StabilityMetadata.fromJson(<String, dynamic>{'settled': false})),
      );
    });

    test('an older host without the key yields null and toJson omits it', () {
      final StabilityMetadata m = StabilityMetadata.fromJson(<String, dynamic>{
        'terminated_by': 'idle',
      });
      expect(m.settled, isNull);
      expect(m.toJson().containsKey('settled'), isFalse);
    });
  });

  group('Observation toJson', () {
    test(
      'round-trips through jsonEncode/jsonDecode for non-trivial fixture',
      () {
        final Map<String, dynamic> wire = <String, dynamic>{
          'document': <String, dynamic>{
            'core': <String, dynamic>{
              'semantics': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 5,
                  'role': 'button',
                  'label': 'Hi',
                  'state': <String>['focused'],
                  'actions': <String>['tap'],
                  'rect': <int>[1, 2, 3, 4],
                },
              ],
              'errors': <Map<String, dynamic>>[],
            },
          },
          'stability': <String, dynamic>{
            'policy': 'quiet_frame',
            'terminated_by': 'quiet_frame',
            'duration_ms': 7,
            'framework_busy': <String, dynamic>{'anyBusy': false},
            'extensions_busy': const <Object>[],
          },
        };
        final Observation a = Observation.fromWire(wire);
        final String enc = jsonEncode(a.toJson());
        // `toJson` writes the typed form, not the reply's.
        final Map<String, dynamic> decoded =
            jsonDecode(enc) as Map<String, dynamic>;
        expect(
          decoded.keys,
          containsAll(<String>['core', 'extensions', 'stability']),
        );
        // Determinism: same inputs -> identical bytes.
        expect(jsonEncode(a.toJson()), equals(jsonEncode(a.toJson())));
      },
    );
  });

  group('Observation equality', () {
    test('value equality on identical content', () {
      final Map<String, dynamic> wire = <String, dynamic>{
        'document': <String, dynamic>{
          'core': <String, dynamic>{
            'semantics': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 1,
                'role': 'button',
                'rect': <int>[0, 0, 1, 1],
              },
            ],
          },
        },
      };
      expect(Observation.fromWire(wire), equals(Observation.fromWire(wire)));
    });

    test('inequality on differing semantics labels', () {
      final Observation a = Observation.fromWire(<String, dynamic>{
        'document': <String, dynamic>{
          'core': <String, dynamic>{
            'semantics': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 1,
                'role': 'button',
                'label': 'a',
                'rect': <int>[0, 0, 1, 1],
              },
            ],
          },
        },
      });
      final Observation b = Observation.fromWire(<String, dynamic>{
        'document': <String, dynamic>{
          'core': <String, dynamic>{
            'semantics': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 1,
                'role': 'button',
                'label': 'b',
                'rect': <int>[0, 0, 1, 1],
              },
            ],
          },
        },
      });
      expect(a, isNot(equals(b)));
    });
  });

  group('Observation.screenshot', () {
    test('Observation.empty() has null screenshot', () {
      expect(Observation.empty().screenshot, isNull);
    });

    test('fromJson populates screenshot from screenshot_png_b64', () {
      final Observation o = Observation.fromJson(<String, dynamic>{
        'screenshot_png_b64': 'AAAA',
      });
      expect(o.screenshot, equals('AAAA'));
    });

    test('toJson omits screenshot_png_b64 when null', () {
      final Observation o = Observation.empty();
      final Map<String, dynamic> json = o.toJson();
      expect(json.containsKey('screenshot_png_b64'), isFalse);
    });

    test('toJson emits screenshot_png_b64 when non-null', () {
      final Observation o = Observation.fromJson(<String, dynamic>{
        'screenshot_png_b64': 'XYZ=',
      });
      final Map<String, dynamic> json = o.toJson();
      expect(json['screenshot_png_b64'], equals('XYZ='));
    });

    test('two Observations with different screenshots are not equal', () {
      final Observation a = Observation.fromJson(<String, dynamic>{
        'screenshot_png_b64': 'A',
      });
      final Observation b = Observation.fromJson(<String, dynamic>{
        'screenshot_png_b64': 'B',
      });
      expect(a, isNot(equals(b)));
    });

    test('screenshot round-trips through toJson + fromJson', () {
      final Observation original = Observation.fromJson(<String, dynamic>{
        'screenshot_png_b64': 'round-trip',
      });
      final Observation restored = Observation.fromJson(original.toJson());
      expect(restored.screenshot, equals('round-trip'));
      expect(restored, equals(original));
    });
  });

  group('route layers', () {
    test('routeLayers decode into RouteLayer, skipping malformed '
        'entries', () {
      final Observation o = Observation.fromJson(<String, dynamic>{
        'core': <String, dynamic>{
          'routeLayers': <Object?>[
            <String, Object?>{'node': 4, 'name': null},
            <String, Object?>{'node': 7, 'name': 'inbox'},
            <String, Object?>{'name': 'no node'},
            'not a map',
          ],
        },
      });
      expect(o.core.routeLayers, const <RouteLayer>[
        RouteLayer(node: 4),
        RouteLayer(node: 7, name: 'inbox'),
      ]);
    });

    test('absent routeLayers is empty', () {
      expect(
        Observation.fromJson(<String, dynamic>{}).core.routeLayers,
        isEmpty,
      );
    });

    test('route layers round-trip through the bundled shape and count in '
        'equality', () {
      final Observation a = Observation.fromJson(<String, dynamic>{
        'core': <String, dynamic>{
          'routeLayers': <Object?>[
            <String, Object?>{'node': 9, 'name': 'Alert'},
          ],
        },
      });
      final Observation restored = Observation.fromJson(
        jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>,
      );
      expect(restored.core.routeLayers, a.core.routeLayers);
      expect(restored, equals(a));
      expect(a, isNot(equals(Observation.fromJson(<String, dynamic>{}))));
    });
  });

  group('a route stack an older run recorded is passed over', () {
    test('routeStack in a typed observation', () {
      final Map<String, dynamic> core = <String, dynamic>{
        'routeLayers': <Object?>[
          <String, Object?>{'node': 4, 'name': 'Home'},
        ],
        'nodes': <String, dynamic>{
          '4': <String, dynamic>{
            'id': 4,
            'role': 'button',
            'label': 'OK',
            'rect': <int>[0, 0, 100, 50],
          },
        },
        'errors': <Object>[],
      };
      final Observation older = Observation.fromJson(<String, dynamic>{
        'core': <String, dynamic>{
          'routeStack': <String>['/home'],
          ...core,
        },
      });
      expect(
        older,
        equals(Observation.fromJson(<String, dynamic>{'core': core})),
      );
      expect((older.toJson()['core'] as Map).keys, <String>[
        'routeLayers',
        'nodes',
        'errors',
      ]);
    });
  });
}
