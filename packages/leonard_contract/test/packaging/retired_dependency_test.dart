import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

const String _retired = 'genesis_perception';

void main() {
  final Directory root = _repositoryRoot();
  final List<Directory> packages = _pubspecDirectories(
    Directory('${root.path}/packages'),
  );

  test('no pubspec names the retired package', () {
    // The eight packages and the example that moved to genesis_tree.
    expect(packages.length, greaterThanOrEqualTo(9));
    for (final Directory package in packages) {
      final File pubspec = File('${package.path}/pubspec.yaml');
      for (final String section in const <String>[
        'dependencies',
        'dev_dependencies',
        'dependency_overrides',
      ]) {
        expect(
          _names(pubspec, section),
          isNot(contains(_retired)),
          reason: '${pubspec.path} names $_retired under $section',
        );
      }
    }
  });

  test('no pubspec overrides genesis_tree', () {
    for (final Directory directory in <Directory>[root, ...packages]) {
      for (final String name in const <String>[
        'pubspec.yaml',
        'pubspec_overrides.yaml',
      ]) {
        final File file = File('${directory.path}/$name');
        if (!file.existsSync()) continue;
        expect(
          _names(file, 'dependency_overrides'),
          isNot(contains('genesis_tree')),
          reason: '${file.path} overrides genesis_tree',
        );
      }
    }
  });

  test('the living documents do not name the retired package', () {
    for (final String path in const <String>[
      'README.md',
      'docs/extension_authoring_guide.md',
      'packages/leonard_contract/README.md',
      'packages/leonard_tmux/README.md',
    ]) {
      expect(
        File('${root.path}/$path').readAsStringSync(),
        isNot(contains(_retired)),
        reason: '$path names $_retired',
      );
    }
  });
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

/// Every directory in [directory] and below that holds a `pubspec.yaml`. Links,
/// directories whose name starts with a dot and `build` directories are left
/// out.
List<Directory> _pubspecDirectories(Directory directory) => <Directory>[
  if (File('${directory.path}/pubspec.yaml').existsSync()) directory,
  for (final FileSystemEntity entity in directory.listSync(followLinks: false))
    if (entity is Directory && !_isSkipped(entity))
      ..._pubspecDirectories(entity),
];

bool _isSkipped(Directory directory) {
  final String name = directory.uri.pathSegments.lastWhere(
    (String segment) => segment.isNotEmpty,
  );
  return name.startsWith('.') || name == 'build';
}

/// The package names under [section] of the YAML [file]. An empty file and a
/// missing section name none.
Set<Object?> _names(File file, String section) {
  final Object? yaml = loadYaml(file.readAsStringSync());
  final Object? entries = yaml is YamlMap ? yaml[section] : null;
  return entries is YamlMap ? entries.keys.toSet() : const <Object?>{};
}
