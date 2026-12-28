import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('leonard_flutter ships the panel that reads the observation, without '
      'grid packages', () {
    final String config = File(
      '../leonard_flutter/extension/devtools/config.yaml',
    ).readAsStringSync();
    final String bundle = File(
      '../leonard_flutter/extension/devtools/build/main.dart.js',
    ).readAsStringSync();

    expect(config, contains('name: leonard'));
    // Not `contains`: a failure would print the whole bundle.
    bool holds(String text) => bundle.contains(text);
    expect(holds('ext.leonard.core.get_stable_observation'), isTrue);
    expect(holds('observation.refresh'), isTrue);
    // In two parts, so that this file does not hold the name itself.
    expect(holds(<String>['get_diagnostics', '_tree'].join()), isFalse);
    // The mark of the agent's cut. The panel holds a copy of the agent, and the
    // app sends that copy an observation whole.
    expect(holds('_truncated'), isTrue);
    expect(_gridPackageReferences(), isEmpty);
  });

  test('the changelog asks for no rebuild of the panel', () {
    expect(
      File('../leonard_flutter/CHANGELOG.md').readAsStringSync(),
      isNot(contains('To do before this section is released')),
    );
  });
}

List<String> _gridPackageReferences() {
  final List<File> sources = <File>[
    File('pubspec.yaml'),
    ...Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((File file) => file.path.endsWith('.dart')),
  ];
  final RegExp gridReference = RegExp(r'(^|package:)grid_');
  return <String>[
    for (final File file in sources)
      for (final String line in file.readAsLinesSync())
        if (gridReference.hasMatch(line)) '${file.path}:$line',
  ];
}
