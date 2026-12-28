/// `lib/main.dart` cannot be imported from a VM `flutter test`: it
/// imports `dart:html`, and `DevToolsExtension` transitively imports
/// `dart:js_interop` / `package:web`. This test therefore gates the
/// production wiring at the SOURCE level. It also pins the self-drive
/// entrypoint outside `lib/`, the dev-only Leonard dependency, and the
/// production extension build target.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leonard_devtools/leonard_devtools.dart';

/// Locates the leonard_devtools package whether the test runner's CWD is
/// the package directory or the repository root.
Directory _packageRoot() {
  var dir = Directory.current.absolute;
  for (var i = 0; i < 6; i++) {
    final localPubspec = File('${dir.path}/pubspec.yaml');
    if (dir.path.endsWith('leonard_devtools') && localPubspec.existsSync()) {
      return dir;
    }

    final nested = Directory('${dir.path}/packages/leonard_devtools');
    if (File('${nested.path}/pubspec.yaml').existsSync()) {
      return nested;
    }
    dir = dir.parent;
  }
  throw StateError('could not locate the leonard_devtools package');
}

Directory _repoRoot() => _packageRoot().parent.parent;

Directory _libDirectory() => Directory('${_packageRoot().path}/lib');

File _mainDart() => File('${_packageRoot().path}/lib/main.dart');

File _extensionRoot() =>
    File('${_packageRoot().path}/lib/src/extension_root.dart');

File _shell() => File('${_packageRoot().path}/lib/src/leonard_shell.dart');

File _selfDriveMain() => File('${_packageRoot().path}/dev/selfdrive_main.dart');

File _library() => File('${_packageRoot().path}/lib/leonard_devtools.dart');

File _pubspec() => File('${_packageRoot().path}/pubspec.yaml');

File _readme() => File('${_packageRoot().path}/README.md');

File _buildScript() =>
    File('${_repoRoot().path}/tool/build_devtools_extension.sh');

/// Returns the source of the `LeonardDevToolsExtension` declaration:
/// from its `class` keyword to the start of the next top-level
/// declaration — its doc comment included, so a later comment that
/// merely *names* a global cannot fail the guard.
String _extensionClassBody(String source) {
  const marker = 'class LeonardDevToolsExtension';
  final start = source.indexOf(marker);
  expect(start, isNonNegative, reason: 'LeonardDevToolsExtension not found');
  final next = source.indexOf(
    RegExp(r'\n(///|class |abstract |typedef |void |final |const )'),
    start + marker.length,
  );
  return next == -1 ? source.substring(start) : source.substring(start, next);
}

void main() {
  final String source = _mainDart().readAsStringSync();

  test('LeonardDevToolsExtension delegates to LeonardExtensionRoot', () {
    final body = _extensionClassBody(source);
    expect(body, contains('LeonardExtensionRoot('));
    expect(body, contains('DevToolsExtension(child: child)'));
    expect(body, contains('scopeFactory: _LiveDevToolsScope.new'));
  });

  test('LeonardDevToolsExtension reads no DevTools global', () {
    final body = _extensionClassBody(source);
    expect(body, isNot(contains('serviceManager')));
    expect(body, isNot(contains('dtdManager')));
  });

  test('the globals reads live in _LiveDevToolsScope', () {
    expect(
      source,
      contains('class _LiveDevToolsScope implements LeonardDevToolsScope'),
    );
    expect(source, contains('serviceManager.connectedState'));
    expect(source, contains('serviceManager.isolateManager.mainIsolate'));
  });

  test('live DTD ACP client reaches discovery and provider construction', () {
    final String rootSource = _extensionRoot().readAsStringSync();
    final String shellSource = _shell().readAsStringSync();

    expect(source, contains('DtdAcpPanelClient.fromConnection('));
    expect(source, contains('() => dtdManager.connection.value'));
    expect(rootSource, contains('acpPanelClient: scope.acpPanelClient'));
    expect(shellSource, contains('acpPanelClient: acpPanelClient'));
    expect(shellSource, contains('buildPanelProvider('));
    expect(shellSource, contains('acpPanelClient: widget.acpPanelClient'));
  });

  group('the panel reads the observation', () {
    test('over the DevTools VM connection, as it is and from a revision', () {
      final String body = _loadObservationBody(source);
      expect(body, contains('serviceManager.service'));
      expect(body, contains('mainIsolate'));
      expect(body, contains('kLeonardExtensionPrefix'));
      expect(body, contains('core.get_stable_observation'));
      expect(body, contains("'policy': 'none'"));
      expect(body, contains("'since': ?since"));
      expect(source, contains('observationLoader => _loadObservation;'));
      // It opens no socket of its own: the web has none to open.
      expect(source, isNot(contains('vm_service_io.dart')));
      expect(source, isNot(contains('vmServiceConnectUri')));
    });

    test('and names the revision it holds from its second call on', () async {
      final List<String?> sinces = <String?>[];
      final ObservationPanelController controller = ObservationPanelController(
        loader: ({String? since}) async {
          sinces.add(since);
          return const <String, Object?>{
            'value': <String, Object?>{
              'revision': 'k-1',
              'document': <String, Object?>{},
            },
          };
        },
      );
      addTearDown(controller.dispose);

      await controller.refresh();
      await controller.refresh();

      expect(sinces, <String?>[null, 'k-1']);
    });

    test('and nothing of the tree it read before', () {
      expect(
        _pubspec().readAsStringSync(),
        isNot(contains('genesis_foundation')),
      );
      final String library = _library().readAsStringSync();
      expect(library, contains("export 'src/observation/"));
      expect(library, isNot(contains('src/diagnostics/')));
      expect(library, isNot(contains('Diagnostics')));
      expect(
        Directory('${_libDirectory().path}/src/diagnostics').existsSync(),
        isFalse,
      );
    });
  });

  test('self-drive entrypoint installs LeonardBinding before shared shell', () {
    final source = _selfDriveMain().readAsStringSync();
    expect(
      source,
      contains(
        "import 'package:leonard_devtools/main.dart' "
        'show LeonardDevToolsExtension;',
      ),
    );
    expect(source, contains('extensions: const <LeonardExtension>[]'));

    final bindingCall = source.indexOf('LeonardBinding.ensureInitialized(');
    final runAppCall = source.indexOf(
      'runApp(const LeonardDevToolsExtension())',
    );
    expect(bindingCall, isNonNegative);
    expect(runAppCall, greaterThan(bindingCall));
  });

  test('leonard_flutter remains a dev dependency', () {
    final source = _pubspec().readAsStringSync();
    final dependenciesStart = source.indexOf('\ndependencies:\n');
    final devDependenciesStart = source.indexOf('\ndev_dependencies:\n');
    final flutterStart = source.indexOf('\nflutter:\n', devDependenciesStart);
    expect(dependenciesStart, isNonNegative);
    expect(devDependenciesStart, greaterThan(dependenciesStart));
    expect(flutterStart, greaterThan(devDependenciesStart));

    final dependencies = source.substring(
      dependenciesStart,
      devDependenciesStart,
    );
    final devDependencies = source.substring(
      devDependenciesStart,
      flutterStart,
    );
    // Version-agnostic on purpose: this guard is about leonard_flutter being a
    // DEV dependency, never a runtime one. Pinning the constraint string broke
    // the test on every leonard_flutter release, and it also weakened the
    // negative assertion below — a runtime `leonard_flutter` at any other
    // version would have slipped past `isNot(matches(...))`.
    final leonardFlutter = RegExp(r'^  leonard_flutter: \S+$', multiLine: true);
    expect(dependencies, isNot(matches(leonardFlutter)));
    expect(devDependencies, matches(leonardFlutter));
  });

  test('production lib imports no leonard_flutter', () {
    final packageRootPath = _packageRoot().path;
    final leonardFlutterImport = RegExp(
      r'''^\s*import\s+['"]package:leonard_flutter/''',
      multiLine: true,
    );
    final offenders =
        _libDirectory()
            .listSync(recursive: true, followLinks: false)
            .whereType<File>()
            .where((file) => file.path.endsWith('.dart'))
            .where(
              (file) => leonardFlutterImport.hasMatch(file.readAsStringSync()),
            )
            .map((file) => file.path.substring(packageRootPath.length + 1))
            .toList()
          ..sort();
    expect(
      offenders,
      isEmpty,
      reason:
          'lib/ must not import dev-only leonard_flutter: '
          '$offenders',
    );
  });

  test('extension build keeps lib/main.dart entrypoint', () {
    final source = _buildScript().readAsStringSync();
    final buildCommands = RegExp(
      r'^flutter pub run devtools_extensions build_and_copy \\$',
      multiLine: true,
    ).allMatches(source);
    final defaultSources = RegExp(
      r'^  --source=\. \\$',
      multiLine: true,
    ).allMatches(source);

    expect(buildCommands, hasLength(2));
    expect(defaultSources, hasLength(2));
    expect(source, isNot(contains('dev/selfdrive_main.dart')));
  });

  test('standalone README documents real self-drive connections', () {
    final source = _readme().readAsStringSync();
    final standaloneStart = source.indexOf(
      '### Standalone web (fast iteration)',
    );
    final inDevToolsStart = source.indexOf('### In-DevTools (real handshake)');
    expect(standaloneStart, isNonNegative);
    expect(inDevToolsStart, greaterThan(standaloneStart));

    final standalone = source.substring(standaloneStart, inDevToolsStart);
    expect(
      standalone,
      contains(
        'simulated environment hosts the extension UI for '
        'standalone development',
      ),
    );
    expect(
      standalone,
      contains('it accepts real Dart VM Service and DTD connections'),
    );
    expect(standalone, contains('`uri` and `dtdUri` query parameters'));
    expect(
      standalone,
      contains('./tool/run_panel_selfdrive.sh [sample-app-device-id]'),
    );
    expect(standalone, contains('fixed port `9101`'));
    expect(
      standalone,
      contains(
        'flutter run -t dev/selfdrive_main.dart -d chrome '
        '--dart-define=use_simulated_environment=true',
      ),
    );
    expect(standalone.toLowerCase(), isNot(contains('fake dtd')));
    expect(standalone.toLowerCase(), isNot(contains('fake vm service')));
  });
}

/// Returns the source of `_loadObservation`: from its declaration to the start
/// of the next static member, so surrounding methods (the probe, the session
/// factory) cannot mask a violation.
String _loadObservationBody(String source) {
  const marker = '_loadObservation({String? since}) async {';
  final start = source.indexOf(marker);
  expect(start, isNonNegative, reason: '_loadObservation not found');
  final next = source.indexOf('static ', start + marker.length);
  return next == -1 ? source.substring(start) : source.substring(start, next);
}
