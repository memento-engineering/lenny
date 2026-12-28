import 'dart:io';

import 'package:test/test.dart';

/// Each name in two parts, so that this file does not hold one itself.
final List<String> _removed = <List<String>>[
  <String>['Perception', 'Reader'],
  <String>['prepareFor', 'Observation'],
  <String>['isPerception', 'Idle'],
  <String>['flushPending', 'At'],
].map((List<String> parts) => parts.join()).toList();

/// What disabled an extension in the agent, each name in two parts as well.
final List<String> _disabling = <List<String>>[
  <String>['ExtensionFailure', 'Tracker'],
  <String>['ExtensionAuto', 'Disabled'],
  <String>['writeExtension', 'Disabled'],
  <String>['disable', 'Extension'],
].map((List<String> parts) => parts.join()).toList();

/// The last version each package released before a perception was built once.
const Map<String, String> _lastReleased = <String, String>{
  'leonard_contract': '0.3.0',
  'leonard_dio': '0.4.1',
  'leonard_flutter': '0.4.5-dev.4',
  'leonard_host': '0.2.4',
  'leonard_native': '0.6.1',
  'leonard_riverpod': '0.4.1',
  'leonard_router': '0.6.0-dev.1',
  'leonard_tmux': '0.3.0',
};

const String _announcement =
    '- **Breaking:** an extension builds its perception once';

/// The last version each package released before a failed extension was shown.
const Map<String, String> _lastReleasedHidingFailures = <String, String>{
  'leonard_acp': '0.2.2',
  'leonard_agent': '0.3.5-dev.2',
  'leonard_cli': '0.4.3',
  'leonard_contract': '0.3.0',
  'leonard_flutter': '0.4.5-dev.4',
  'leonard_host': '0.2.4',
};

const String _failureAnnouncement =
    '- **Breaking:** a failed extension is shown in place and never disabled.';

/// The call that served the diagnostics tree, in two parts as well.
final String _diagnosticsCall = <String>['get_diagnostics', '_tree'].join();

/// What made, cut and showed that tree, each name in two parts as well.
final List<String> _diagnosticsTree = <String>[
  _diagnosticsCall,
  ...<List<String>>[
    <String>['_buildDiagnostics', 'Tree'],
    <String>['encodeWith', 'Budget'],
    <String>['debugSetDiagnostics', 'BudgetForTesting'],
    <String>['decodeDiagnostics', 'Snapshot'],
    <String>['TreeSnapshot', 'View'],
  ].map((List<String> parts) => parts.join()),
];

/// The last version each package released with the diagnostics tree.
const Map<String, String> _lastReleasedWithDiagnosticsTree = <String, String>{
  'leonard_contract': '0.3.0',
  'leonard_devtools': '0.4.1',
  'leonard_flutter': '0.4.5-dev.4',
  'leonard_host': '0.2.4',
};

const String _diagnosticsAnnouncement =
    '- **Breaking:** the diagnostics tree is gone, and a host gives its tree as '
    'text.';

void main() {
  final Directory root = _repositoryRoot();

  test('no Dart file names a removed perception member', () {
    final List<File> files = _dartFiles(root);
    // This package alone has more, so an empty walk cannot pass.
    expect(files.length, greaterThan(20));
    expect(<String>[
      for (final File file in files)
        for (final String name in _namedIn(file, _removed))
          '${file.path} names $name',
    ], isEmpty);
  });

  test('no Dart file names what disabled an extension', () {
    final List<File> files = _dartFiles(root);
    expect(files.length, greaterThan(20));
    expect(<String>[
      for (final File file in files)
        for (final String name in _namedIn(file, _disabling))
          '${file.path} names $name',
    ], isEmpty);
  });

  test('the guide and the agent manual name no removed perception member', () {
    for (final String path in const <String>[
      'docs/extension_authoring_guide.md',
      'AGENTS.md',
    ]) {
      expect(
        _namedIn(File('${root.path}/$path'), _removed),
        isEmpty,
        reason: path,
      );
    }
  });

  test('the docs say that a failed extension is shown and never disabled', () {
    String read(String path) => File('${root.path}/$path').readAsStringSync();

    final String guide = read('docs/extension_authoring_guide.md');
    expect(
      guide,
      contains('A part that may fail belongs in a component of its own.'),
    );
    expect(guide, isNot(contains('fragment out')));
    expect(guide, isNot(contains('is left out')));

    final String kept = read('docs/migrations/kept-mounted-observations.md');
    expect(kept, contains('is shown in place'));
    expect(kept, isNot(contains('fragment out')));

    expect(
      read('docs/migrations/genesis-data-renderer.md'),
      isNot(contains('leaves out the fragment')),
    );
    for (final String path in const <String>[
      'docs/RUNBOOK-e2e-dogfood.md',
      '.agents/agents/lenny-driver.agent.md',
    ]) {
      expect(read(path), isNot(contains('auto-disabled')), reason: path);
    }
  });

  test('no Dart file names the diagnostics tree', () {
    // The agent has a cut of its own, which one of these names is part of.
    final String agent = '${root.path}/packages/leonard_agent/';
    final List<File> files = <File>[
      for (final File file in _dartFiles(root))
        if (!file.path.startsWith(agent)) file,
    ];
    expect(files.length, greaterThan(20));
    expect(<String>[
      for (final File file in files)
        for (final String name in _namedIn(file, _diagnosticsTree))
          '${file.path} names $name',
    ], isEmpty);
  });

  test('the docs name the observation and the dump and no diagnostics '
      'tree', () {
    const List<String> current = <String>[
      'packages/leonard_devtools/README.md',
      'packages/leonard_flutter/README.md',
      'packages/leonard_contract/README.md',
      'docs/extension_authoring_guide.md',
    ];
    for (final String path in current) {
      final String text = File('${root.path}/$path').readAsStringSync();
      // With either first letter.
      expect(text, contains('bservation'), reason: path);
      expect(text, contains('dump_tree'), reason: path);
    }
    for (final String path in const <String>[
      ...current,
      'docs/migrations/genesis-data-renderer.md',
      'docs/migrations/genesis-component-api.md',
    ]) {
      expect(
        _namedIn(File('${root.path}/$path'), <String>[
          _diagnosticsCall,
          'ObservationTree.project',
        ]),
        isEmpty,
        reason: path,
      );
    }
  });

  test('each changelog announces the perception that is built once', () {
    _lastReleased.forEach((String package, String version) {
      _expectAnnounced(root, package, _announcement, above: version);
    });
  });

  test('each changelog announces the failed extension that is shown in '
      'place', () {
    _lastReleasedHidingFailures.forEach((String package, String version) {
      _expectAnnounced(root, package, _failureAnnouncement, above: version);
    });
  });

  test('each changelog announces that the diagnostics tree is gone', () {
    _lastReleasedWithDiagnosticsTree.forEach((String package, String version) {
      _expectAnnounced(root, package, _diagnosticsAnnouncement, above: version);
    });
  });
}

/// Expects one line of the changelog of [package] to start with
/// [announcement], below the newest heading and above that of the version
/// [above].
void _expectAnnounced(
  Directory root,
  String package,
  String announcement, {
  required String above,
}) {
  final String path = 'packages/$package/CHANGELOG.md';
  final List<String> lines = File('${root.path}/$path').readAsLinesSync();
  final List<int> announced = <int>[
    for (final (int index, String line) in lines.indexed)
      if (line.startsWith(announcement)) index,
  ];

  expect(announced, hasLength(1), reason: path);
  // The version below and not the word above, which a release replaces.
  final int newest = lines.indexWhere((String line) => line.startsWith('## '));
  final int released = lines.indexOf('## $above');
  expect(released, isNonNegative, reason: '$path has no $above');
  expect(announced.single, greaterThan(newest), reason: path);
  expect(announced.single, lessThan(released), reason: path);
}

/// Those of [names] that the text of [file] holds.
Iterable<String> _namedIn(File file, List<String> names) {
  final String text = file.readAsStringSync();
  return names.where(text.contains);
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
