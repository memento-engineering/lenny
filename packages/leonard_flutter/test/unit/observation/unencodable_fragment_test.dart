import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genesis_tree/data.dart' as genesis;
import 'package:genesis_tree/genesis_tree.dart' as genesis;
import 'package:leonard_flutter/contract.dart';
import 'package:leonard_flutter/leonard_flutter.dart';

/// Its fragment holds [value] in one field.
class _OneField extends LeonardExtension with PerceptionExtension {
  const _OneField(this.namespace, this.value);

  @override
  final String namespace;
  final Object value;

  @override
  List<LeonardTool> get tools => const <LeonardTool>[];
  @override
  Future<void> initialize(ExtensionContext ctx) async {}
  @override
  genesis.Component buildPerception() => genesis.Node(
    namespace,
    children: <genesis.Component>[genesis.Field('value', value)],
  );
  @override
  Future<BusyState> busyState() async => BusyState.idle;
  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}
  @override
  Future<void> dispose() async {}
}

void main() {
  test('a fragment with a NaN costs only its own extension', () async {
    if (!kDebugMode) return;
    final LeonardBinding binding = LeonardBinding.ensureInitialized(
      extensions: const <LeonardExtension>[
        _OneField('unencodable', double.nan),
        _OneField('healthy', 1),
      ],
    )!;
    binding.debugSetPolicyLoopSeamsForTesting(
      waitForFrame: () async {},
      nowMs: () => 100,
    );
    await Future<void>.delayed(Duration.zero);

    final String body = await binding.invokeServiceExtension(
      'ext.leonard.core.get_stable_observation',
      const <String, String>{'actionRelativeBudgetMs': '1'},
    );

    final Map<String, Object?> obs =
        (jsonDecode(body) as Map<String, Object?>)['value']!
            as Map<String, Object?>;
    final Map<String, Object?> document =
        obs['document']! as Map<String, Object?>;
    expect(document.keys, <String>['core', 'unencodable', 'healthy']);
    expect(document['unencodable'], <String, Object?>{
      'error': <String, Object?>{
        'message': contains('NaN'),
        'context': 'writing the fragment of unencodable',
      },
    });
    expect(document['healthy'], <String, Object?>{'value': 1});
  });
}
