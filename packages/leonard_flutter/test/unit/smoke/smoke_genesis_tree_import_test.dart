import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genesis_tree/data.dart' as genesis;
import 'package:genesis_tree/genesis_tree.dart' as genesis;
import 'package:leonard_flutter/contract.dart';

/// Smoke test for the genesis→lenny dependency edge.
///
/// Confirms the hosted `genesis_tree` dependency and its two public libraries
/// (`package:genesis_tree/genesis_tree.dart` and
/// `package:genesis_tree/data.dart`) compile from inside the lenny workspace
/// without retargeting Flutter's identically named types, and that the Flutter
/// contract exports the reader.
void main() {
  test('Flutter and Genesis tree vocabularies remain distinct', () {
    expect(genesis.Node, isNotNull);
    expect(PerceptionReader, isNotNull);
    expect(Element, isNot(same(genesis.Element)));
    expect(BuildContext, isNot(same(genesis.BuildContext)));
  });
}
