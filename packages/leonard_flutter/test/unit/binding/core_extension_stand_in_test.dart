/// A harness that makes a [CoreExtension] for its tools and gives it no
/// perception. In a file of its own: a process holds one binding.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:leonard_flutter/leonard_flutter.dart';

void main() {
  test('a CoreExtension given no perception keeps the core of the '
      'host', () async {
    final LeonardBinding binding = LeonardBinding.ensureInitialized(
      extensions: <LeonardExtension>[
        CoreExtension(semantics: SemanticsCapture()),
      ],
      installCoreExtension: false,
    )!;
    addTearDown(LeonardBinding.debugReset);
    binding.debugSetPolicyLoopSeamsForTesting(
      waitForFrame: () async {},
      nowMs: () => 100,
    );

    final String body = await binding.invokeServiceExtension(
      'ext.leonard.core.get_stable_observation',
      const <String, String>{'actionRelativeBudgetMs': '1'},
    );
    final Map<String, Object?> obs =
        (jsonDecode(body) as Map<String, Object?>)['value']!
            as Map<String, Object?>;

    expect(obs.keys, <String>['revision', 'document', 'stability']);
    final Map<String, Object?> document =
        obs['document']! as Map<String, Object?>;
    expect(document.keys, <String>['core']);
    expect((document['core']! as Map<String, Object?>).keys, <String>[
      'semantics',
      'route_layers',
      'errors',
    ]);
  });
}
