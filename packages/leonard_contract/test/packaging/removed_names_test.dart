import 'dart:io';

import 'package:test/test.dart';

/// Each name in two parts, so that this file does not hold one itself.
final List<String> _removed = <List<String>>[
  <String>['Perception', 'Reader'],
  <String>['prepareFor', 'Observation'],
  <String>['isPerception', 'Idle'],
  <String>['flushPending', 'At'],
].map((List<String> parts) => parts.join()).toList();

void main() {
  final Directory root = _repositoryRoot();

  test('no Dart file names a removed perception member', () {
    final List<File> files = _dartFiles(root);
    // This package alone has more, so an empty walk cannot pass.
    expect(files.length, greaterThan(20));
    expect(<String>[
      for (final File file in files)
        for (final String name in _namedIn(file)) '${file.path} names $name',
    ], isEmpty);
  });
}

Iterable<String> _namedIn(File file) {
  final String text = file.readAsStringSync();
  return _removed.where(text.contains);
}

/// The folder that holds this package under `packages/`, found by walking up
/// from the current directory.
Directory _repositoryRoot() {
  Directory directory = Directory.current.absolute;
  while (!File(
    '${directory.path}/packages/leonard_contract/pubspec.yaml',
  ).existsSync()) {
    if (directory.parent.path == directory.path) {
      throw StateError(
        'No folder above ${Directory.current.path} holds '
        'packages/leonard_contract/pubspec.yaml.',
      );
    }
    directory = directory.parent;
  }
  return directory;
}

/// Every Dart file in [directory] and below. Links, directories whose name
/// starts with a dot and `build` directories are left out.
List<File> _dartFiles(Directory directory) => <File>[
  for (final FileSystemEntity entity in directory.listSync(followLinks: false))
    if (entity is File && entity.path.endsWith('.dart'))
      entity
    else if (entity is Directory && !_isSkipped(entity))
      ..._dartFiles(entity),
];

bool _isSkipped(Directory directory) {
  final String name = directory.uri.pathSegments.lastWhere(
    (String segment) => segment.isNotEmpty,
  );
  return name.startsWith('.') || name == 'build';
}
