import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// End-to-end exit-code smoke tests against the CLI binary. Spawns
/// `dart run` as a subprocess so stdout/stderr are real OS streams.
void main() {
  // Resolve the CLI entrypoint relative to the package root regardless
  // of which directory `dart test` was invoked from.
  final String packageRoot = _findPackageRoot();
  final String entrypoint = p.join(packageRoot, 'bin', 'leonard_cli.dart');

  group('leonard_cli smoke', () {
    test('--help exit 0 + AGENTS.md path', () async {
      final ProcessResult r = await Process.run(
        Platform.resolvedExecutable,
        <String>['run', entrypoint, '--help'],
        workingDirectory: packageRoot,
      );
      expect(r.exitCode, 0, reason: 'stderr: ${r.stderr}');
      final String out = r.stdout as String;
      expect(out, contains('leonard_cli/templates/AGENTS.md'));
      expect(out, contains('--vm-uri'));
      expect(out, contains('--goal'));
      expect(out, contains('--goal-file'));
      expect(out, contains('--model'));
      expect(out, contains('--harness'));
      expect(out, contains('--model-id'));
      expect(out, contains('--reasoning-effort'));
      expect(out, contains('--max-tokens'));
      expect(out, contains('--output'));
      expect(out, contains('--policy'));
      expect(out, contains('--extensions'));
      expect(out, contains('--action-env'));
      expect(out, contains('--core-budget-bytes'));
      expect(out, contains('--probe-artifact'));
      expect(out, contains('--goldens-dir'));
      expect(out, contains('--frames-dir'));
      expect(out, contains('--update-goldens'));
      expect(out, contains('--golden-channel-tolerance'));
      expect(out, contains('--golden-max-diff-ratio'));
    });

    test('the core budget help names the agent', () async {
      final ProcessResult r = await Process.run(
        Platform.resolvedExecutable,
        <String>['run', entrypoint, '--help'],
        workingDirectory: packageRoot,
      );
      expect(r.exitCode, 0, reason: 'stderr: ${r.stderr}');
      // The help wraps, so each run of white space counts as one space.
      final String help = (r.stdout as String).replaceAll(RegExp(r'\s+'), ' ');
      expect(
        help,
        contains(
          'byte budget the agent applies to the core of each observation',
        ),
      );
    });

    test('README documents the image-golden workflow', () {
      final String readme = File(
        p.join(packageRoot, 'README.md'),
      ).readAsStringSync();

      expect(readme, contains('20260507T141503Z.frames/'));
      expect(readme, contains('outer.frames/'));
      expect(readme, contains('capture-only'));
      expect(readme, contains('--goldens-dir image_goldens --update-goldens'));
      expect(readme, contains('never deletes or'));
      expect(readme, contains('prunes frame or run directories'));
    });

    test('missing --vm-uri exits 64', () async {
      final ProcessResult r = await Process.run(
        Platform.resolvedExecutable,
        <String>['run', entrypoint, '--goal', 'x'],
        workingDirectory: packageRoot,
      );
      expect(r.exitCode, 64);
      expect(r.stderr, contains('--vm-uri'));
    });

    test(
      'missing action environment exits 64 before output or VM access',
      () async {
        final Directory temp = await Directory.systemTemp.createTemp(
          'leonard-action-env-smoke-',
        );
        addTearDown(() => temp.delete(recursive: true));
        final String output = p.join(temp.path, 'must-not-exist.jsonl');
        const String missingName = 'LEONARD_HELP_SMOKE_MISSING';

        final ProcessResult r = await Process.run(
          Platform.resolvedExecutable,
          <String>[
            'run',
            entrypoint,
            '--vm-uri',
            'ws://127.0.0.1:1/ws',
            '--goal',
            'x',
            '--output',
            output,
            '--action-env',
            missingName,
          ],
          workingDirectory: packageRoot,
          environment: <String, String>{missingName: ''},
        );

        expect(r.exitCode, 64);
        expect(r.stderr, contains(missingName));
        expect(r.stderr, isNot(contains('failed to connect')));
        expect(File(output).existsSync(), isFalse);
      },
    );
  }, timeout: const Timeout(Duration(seconds: 60)));
}

String _findPackageRoot() {
  Directory dir = Directory.current;
  for (int i = 0; i < 8; i++) {
    final File pubspec = File(p.join(dir.path, 'pubspec.yaml'));
    if (pubspec.existsSync()) {
      final String contents = pubspec.readAsStringSync();
      if (contents.contains('name: leonard_cli')) {
        return dir.path;
      }
    }
    final Directory parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  // Fallback — assume the conventional checkout layout.
  return p.normalize(p.join(Directory.current.path, 'packages', 'leonard_cli'));
}
