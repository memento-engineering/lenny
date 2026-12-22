#!/usr/bin/env bash
# The repository's gate: what CI's analyze-and-test and grid-assets jobs run, less the devtools
# bundle, which needs a web build. The grid station runs it as a bead's validation plan.
set -euo pipefail
cd "$(dirname "$0")/.."

step() { echo; echo "gate: $*"; }

# The analysis server keeps its plugins' state here in place of the home directory, which the
# station's sandbox refuses it.
export ANALYZER_STATE_LOCATION_OVERRIDE="${TMPDIR:-/tmp}/dart-server"

# The station runs a plan offline first: its package cache already holds what a build resolved.
fetch() { dart pub get --offline >/dev/null 2>&1 || dart pub get; }


# `flutter` writes to its own install each time it starts, which the station's sandbox refuses. Its
# bundled Dart and its tool's snapshot do the same work without that, and without its install's lock.
FLUTTER_ROOT=$(cd "$(dirname "$(command -v flutter)")/.." && pwd)
export FLUTTER_ALREADY_LOCKED=true FLUTTER_ROOT PATH="$FLUTTER_ROOT/bin/cache/dart-sdk/bin:$PATH"
flutter_tool() {
  dart --packages="$FLUTTER_ROOT/packages/flutter_tools/.dart_tool/package_config.json" \
    "$FLUTTER_ROOT/bin/cache/flutter_tools.snapshot" --no-version-check --suppress-analytics "$@"
}

# Every test but one, which drives a real tmux, whose socket under /tmp the station's sandbox
# refuses. CI runs it.
sandboxed='^(?!.*drives a live tmux host over the VM service end-to-end)'

step workspace; fetch
dart analyze
dart format --output=none --set-exit-if-changed .
./tool/check_no_dart_io.sh

step scripts
./tool/publish_scrub.sh --all
./tool/publish_guard_test.sh
# leonard_drive_test.sh stays CI's: the script it tests writes outside TMPDIR on macOS, which the
# station's sandbox refuses.
./gc_pack/leonard/tests/doctor_test.sh

step grid_assets/leonard_grid_assets
(cd grid_assets/leonard_grid_assets && fetch && dart analyze && dart format --output=none --set-exit-if-changed . && dart test)

for d in packages/*/ packages/leonard_flutter/example/*/; do
  [[ -d $d/test ]] || continue
  step "test $d"
  if grep -q 'sdk: flutter' "$d/pubspec.yaml"; then
    (cd "$d" && flutter_tool test --no-pub)
  else
    (cd "$d" && dart test --name "$sandboxed")
  fi
done
