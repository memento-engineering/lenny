// ignore_for_file: deprecated_member_use

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:leonard_contract/leonard_contract.dart';
import 'package:test/test.dart';

void main() {
  test(
    'canonical and deprecated overrides remain synchronous and identical',
    () {
      const CanonicalExtension canonical = CanonicalExtension();
      const LegacyExtension legacy = LegacyExtension();
      final Component Function() canonicalBuild = canonical.buildPerception;
      final Seed Function() legacyBuild = legacy.buildPerception;
      final ObservationTree tree = ObservationTree(
        sources: <String, Component Function()>{
          canonical.namespace: canonicalBuild,
          legacy.namespace: legacyBuild,
        },
        log: printOnFailure,
      );
      addTearDown(tree.dispose);

      expect(tree.read(), <String, Object?>{
        'canonical': <String, Object?>{'value': 1},
        'legacy': <String, Object?>{'value': 1},
      });
    },
  );
}

class CanonicalExtension extends LeonardExtension with PerceptionExtension {
  const CanonicalExtension();

  @override
  String get namespace => 'canonical';

  @override
  List<LeonardTool> get tools => const <LeonardTool>[];

  @override
  Future<void> initialize(ExtensionContext ctx) async {}

  @override
  Component buildPerception() => const _ExamplePerception();

  @override
  Future<BusyState> busyState() async => BusyState.idle;

  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}

  @override
  Future<void> dispose() async {}
}

class LegacyExtension extends LeonardExtension with PerceptionExtension {
  const LegacyExtension();

  @override
  String get namespace => 'legacy';

  @override
  List<LeonardTool> get tools => const <LeonardTool>[];

  @override
  Future<void> initialize(ExtensionContext ctx) async {}

  @override
  Seed buildPerception() => const _ExamplePerception();

  @override
  Future<BusyState> busyState() async => BusyState.idle;

  @override
  Future<void> onActionExecuted(ExecutedAction action) async {}

  @override
  Future<void> dispose() async {}
}

class _ExamplePerception extends StatelessComponent {
  const _ExamplePerception();

  @override
  Component build(BuildContext context) =>
      const Node('example', children: <Component>[Field('value', 1)]);
}
