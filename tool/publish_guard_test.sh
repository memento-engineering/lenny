#!/usr/bin/env bash
# Offline test of tool/publish_guard.sh and the tool/publish_scrub.sh it runs.
# A fake `curl`, first on PATH, serves every pub.dev read from
# tool/test_fixtures/publish_guard/pub_dev/ and refuses any other URL, so no
# case touches the network.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
SCRIPT="$ROOT/tool/publish_guard.sh"
SCRUB="$ROOT/tool/publish_scrub.sh"
PARSER="$ROOT/tool/pubspec_scalar.sh"
FIXTURES="$ROOT/tool/test_fixtures/publish_guard"
REPO="$FIXTURES/repo"
PUB_DEV="$FIXTURES/pub_dev"
readonly PUB_DEV_PREFIX='https://pub.dev/api/packages/'

for script in "$SCRIPT" "$SCRUB"; do
  [[ -x "$script" ]] || {
    printf 'publish_guard_test: script is not executable: %s\n' "$script" >&2
    exit 1
  }
  bash -n "$script"
done
# Sourced, never executed, so it needs no executable bit.
bash -n "$PARSER"

TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/publish-guard-test.XXXXXX")"
cleanup() {
  rm -rf -- "$TEST_ROOT"
}
trap cleanup EXIT

CURL_LOG="$TEST_ROOT/curl.log"
mkdir -p "$TEST_ROOT/bin" "$TEST_ROOT/logs"
{
  printf '%s\n' '#!/usr/bin/env bash'
  printf '%s\n' 'set -euo pipefail'
  printf 'log=%q\n' "$CURL_LOG"
  printf 'pub_dev=%q\n' "$PUB_DEV"
  printf 'prefix=%q\n' "$PUB_DEV_PREFIX"
  printf '%s\n' 'url="${!#}"'
  printf '%s\n' 'printf "%s\n" "$url" >>"$log"'
  printf '%s\n' 'if [[ "$url" != "$prefix"* ]]; then'
  printf '%s\n' '  printf "fake curl: refusing %s\n" "$url" >&2'
  printf '%s\n' '  exit 2'
  printf '%s\n' 'fi'
  printf '%s\n' 'listing="$pub_dev/${url##*/}.json"'
  printf '%s\n' 'if [[ -f "$listing" ]]; then'
  printf '%s\n' '  cat "$listing"'
  printf '%s\n' 'else'
  printf '%s\n' '  printf "curl: (22) The requested URL returned error: 404\n" >&2'
  printf '%s\n' '  exit 22'
  printf '%s\n' 'fi'
} >"$TEST_ROOT/bin/curl"
chmod +x "$TEST_ROOT/bin/curl"
export PATH="$TEST_ROOT/bin:$PATH"

OUT="$TEST_ROOT/stdout"
ERR="$TEST_ROOT/stderr"
case_index=0
passed=0
status=0
case_name=''
case_log=''

# Runs script $2 from directory $1 with the further arguments, capturing its
# stdout, stderr, exit status and the pub.dev reads it made.
run_script() {
  local directory="$1" script="$2"
  shift 2
  case_index=$((case_index + 1))
  case_log="$TEST_ROOT/logs/case-$case_index.log"
  : >"$CURL_LOG"
  set +e
  (cd "$directory" && "$script" "$@") >"$OUT" 2>"$ERR"
  status=$?
  set -e
  cp -f "$CURL_LOG" "$case_log"
}

# Runs the guard from the fixture repository root.
run_guard() {
  run_script "$REPO" "$SCRIPT" "$@"
}

# Runs the scrub from the fixture repository root.
run_scrub() {
  run_script "$REPO" "$SCRUB" "$@"
}

pass() {
  passed=$((passed + 1))
  printf 'ok - %s\n' "$case_name"
}

fail_case() {
  printf 'not ok - %s\n' "$case_name"
  printf '# %s\n' "$1"
  printf '# exit status: %s\n' "$status"
  printf '# stdout:\n'
  sed 's/^/#   /' "$OUT"
  printf '# stderr:\n'
  sed 's/^/#   /' "$ERR"
  printf '# pub.dev reads:\n'
  sed 's/^/#   /' "$case_log"
  exit 1
}

expect_status() {
  [[ "$status" -eq "$1" ]] || fail_case "expected exit $1"
}

# Requires a line of file $1 beginning with $2 that contains each further
# argument as fixed text.
expect_line() {
  local file="$1" prefix="$2" line needle matched
  shift 2
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" == "$prefix"* ]] || continue
    matched=1
    for needle in "$@"; do
      [[ "$line" == *"$needle"* ]] || matched=0
    done
    [[ "$matched" -eq 1 ]] && return 0
  done <"$file"
  fail_case "expected a line beginning '$prefix' in $(basename "$file")"
}

expect_empty() {
  [[ ! -s "$1" ]] || fail_case "expected $(basename "$1") to be empty"
}

# Requires that no line of file $1 contains $2 as fixed text.
expect_no_mention() {
  ! grep -Fq -- "$2" "$1" ||
    fail_case "expected no mention of '$2' in $(basename "$1")"
}

# Requires the case's pub.dev reads to be exactly the given URLs, in order.
expect_reads() {
  local expected=''
  local url
  for url in "$@"; do
    expected="$expected$url"$'\n'
  done
  [[ "$(cat "$case_log")"$'\n' == "$expected" ||
    ("$#" -eq 0 && ! -s "$case_log") ]] ||
    fail_case "expected pub.dev reads: $*"
}

# Writes package $2 under $1/packages/: a pubspec with the whole publish_to
# line $3, or none when it is empty, and a README holding the line $4.
write_package() {
  local root="$1" name="$2" publish_to="$3" readme="$4"
  local dir="$root/packages/$name"
  mkdir -p "$dir"
  {
    printf 'name: %s\n' "$name"
    printf 'description: A package the publish scrub test writes.\n'
    printf 'version: 0.1.0\n'
    if [[ -n "$publish_to" ]]; then
      printf '%s\n' "$publish_to"
    fi
  } >"$dir/pubspec.yaml"
  printf '%s\n' "$readme" >"$dir/README.md"
}

case_name='passes a tag whose version, changelog and siblings check out'
run_guard leonard_beta-v0.3.0 packages/leonard_beta
expect_status 0
expect_line "$OUT" 'publish_guard: PASS leonard_beta-v0.3.0'
expect_empty "$ERR"
expect_reads "${PUB_DEV_PREFIX}leonard_alpha"
pass

case_name='passes a prerelease tag'
run_guard leonard_epsilon-v0.5.0-dev.1
expect_status 0
expect_line "$OUT" 'publish_guard: PASS leonard_epsilon-v0.5.0-dev.1'
expect_reads
pass

case_name='passes a grid_assets package found without a directory argument'
run_guard leonard_grid_fixture-v0.1.0-rc.2
expect_status 0
expect_line "$OUT" 'publish_guard: PASS leonard_grid_fixture-v0.1.0-rc.2'
expect_reads "${PUB_DEV_PREFIX}leonard_alpha" "${PUB_DEV_PREFIX}leonard_beta"
pass

case_name='refuses a tag whose version differs from the pubspec'
run_guard leonard_beta-v0.3.1
expect_status 1
expect_line "$ERR" 'publish_guard: FAIL version:' 0.3.1 0.3.0
pass

case_name='refuses a version with no CHANGELOG heading'
run_guard leonard_gamma-v0.1.0
expect_status 1
expect_line "$ERR" 'publish_guard: FAIL changelog:'
pass

case_name='refuses a sibling whose declared version pub.dev does not list'
run_guard leonard_delta-v0.2.0
expect_status 1
expect_line "$ERR" 'publish_guard: FAIL dependency: leonard_epsilon 0.5.0-dev.1'
pass

case_name='refuses a sibling whose pub.dev listing cannot be read'
run_guard leonard_zeta-v0.1.0
expect_status 1
expect_line "$ERR" \
  "publish_guard: FAIL dependency: cannot read ${PUB_DEV_PREFIX}leonard_eta"
pass

case_name='refuses a pubspec that names another package'
run_guard leonard_alpha-v1.2.0 packages/leonard_beta
expect_status 1
expect_line "$ERR" 'publish_guard: FAIL name:'
pass

case_name='refuses a malformed tag'
run_guard leonard_alpha-1.2.0
expect_status 64
expect_line "$ERR" 'publish_guard: FAIL tag:'
pass

case_name='scrub: refuses a call without one argument'
run_scrub
expect_status 64
run_scrub packages/leonard_beta packages/leonard_iota
expect_status 64
pass

case_name='scrub: refuses a directory that does not exist'
run_scrub packages/leonard_absent
expect_status 64
expect_line "$ERR" 'publish_scrub: FAIL usage:' packages/leonard_absent
pass

case_name='scrub: refuses when its pattern file is missing'
mkdir -p "$TEST_ROOT/scrub-alone"
cp -f "$SCRUB" "$TEST_ROOT/scrub-alone/publish_scrub.sh"
run_script "$REPO" "$TEST_ROOT/scrub-alone/publish_scrub.sh" \
  packages/leonard_beta
expect_status 66
expect_line "$ERR" 'publish_scrub: FAIL patterns:'
pass

case_name='scrub: refuses when grep cannot read its patterns'
mkdir -p "$TEST_ROOT/scrub-malformed"
cp -f "$SCRUB" "$TEST_ROOT/scrub-malformed/publish_scrub.sh"
cp -f "$PARSER" "$TEST_ROOT/scrub-malformed/pubspec_scalar.sh"
printf '[\n' >"$TEST_ROOT/scrub-malformed/publish_scrub.txt"
run_script "$REPO" "$TEST_ROOT/scrub-malformed/publish_scrub.sh" \
  packages/leonard_beta
expect_status 1
expect_line "$ERR" \
  'publish_scrub: FAIL packages/leonard_beta: grep could not read it'
expect_empty "$OUT"
pass

# Compared byte for byte: a command substitution would drop a trailing empty
# line, and an empty pattern matches every line.
case_name='the pattern file holds four portable patterns'
{
  printf '%s\n' 'ADR-?[0-9]'
  printf '%s\n' '(^|[^[:alnum:]_])(the[[:space:]]+register|decision(-|[[:space:]]+)register)([^[:alnum:]_]|$)'
  printf '%s\n' '(^|[^[:alnum:]_])A[0-9]{1,2}([^[:alnum:]_]|$)'
  printf '%s\n' '(^|[^[:alnum:]_])spike([^[:alnum:]_]|$)'
} >"$TEST_ROOT/patterns"
cmp -s "$TEST_ROOT/patterns" "$ROOT/tool/publish_scrub.txt" ||
  fail_case 'tool/publish_scrub.txt does not hold exactly the four patterns'
while IFS= read -r pattern || [[ -n "$pattern" ]]; do
  [[ -n "$pattern" ]] || fail_case 'a pattern is empty'
  [[ "$pattern" != *\\* ]] || fail_case "a pattern has a backslash: $pattern"
done <"$ROOT/tool/publish_scrub.txt"
pass

case_name='scrub --all: scans every publishable package and skips publish_to none'
run_scrub --all
expect_status 1
expect_line "$ERR" 'publish_scrub: FAIL packages/leonard_theta/CHANGELOG.md:3:'
expect_line "$ERR" \
  'publish_scrub: FAIL packages/leonard_kappa/lib/leonard_kappa.dart:1:'
expect_line "$OUT" 'publish_scrub: PASS packages/leonard_iota'
expect_line "$OUT" 'publish_scrub: PASS packages/leonard_lambda'
expect_line "$OUT" 'publish_scrub: PASS grid_assets/leonard_grid_fixture'
expect_no_mention "$OUT" leonard_mu
expect_no_mention "$ERR" leonard_mu
pass

case_name='scrub --all: refuses a tree with no publishable package'
mkdir -p "$TEST_ROOT/unpublishable/packages"
cp -Rf "$REPO/packages/leonard_mu" "$TEST_ROOT/unpublishable/packages/"
run_script "$TEST_ROOT/unpublishable" "$SCRUB" --all
expect_status 1
expect_line "$ERR" 'publish_scrub: FAIL --all: no publishable package'
pass

# Each opted-out README is a hit, so a package scanned by mistake is named.
case_name='scrub --all: skips publish_to none in every form it is written'
tree="$TEST_ROOT/opted-out"
write_package "$tree" opted_plain 'publish_to: none' 'See ADR-7.'
write_package "$tree" opted_single "publish_to: 'none'" 'See ADR-7.'
write_package "$tree" opted_double 'publish_to: "none"' 'See ADR-7.'
write_package "$tree" opted_plain_comment \
  'publish_to: none # internal' 'See ADR-7.'
write_package "$tree" opted_single_comment \
  "publish_to: 'none' # internal" 'See ADR-7.'
write_package "$tree" opted_double_comment \
  'publish_to: "none" # internal' 'See ADR-7.'
write_package "$tree" open_clean '' 'Clean text.'
run_script "$tree" "$SCRUB" --all
expect_status 0
expect_line "$OUT" 'publish_scrub: PASS packages/open_clean'
expect_empty "$ERR"
expect_no_mention "$OUT" opted_
pass

case_name='scrub --all: scans a package whose publish_to is not exactly none'
tree="$TEST_ROOT/not-opted-out"
write_package "$tree" open_nonesuch 'publish_to: nonesuch' 'Clean text.'
write_package "$tree" open_url \
  'publish_to: https://pub.example.com' 'Clean text.'
write_package "$tree" open_unset '' 'Clean text.'
run_script "$tree" "$SCRUB" --all
expect_status 0
expect_empty "$ERR"
expect_line "$OUT" 'publish_scrub: PASS packages/open_nonesuch'
expect_line "$OUT" 'publish_scrub: PASS packages/open_url'
expect_line "$OUT" 'publish_scrub: PASS packages/open_unset'
pass

# No opt-out can be read from it, so it is scanned. It holds no publish_to
# line, so the case also passes for root, which reads a file whatever its mode.
case_name='scrub --all: scans a package whose pubspec cannot be read'
tree="$TEST_ROOT/unreadable"
write_package "$tree" open_unreadable '' 'Clean text.'
chmod 000 "$tree/packages/open_unreadable/pubspec.yaml"
run_script "$tree" "$SCRUB" --all
expect_status 0
expect_line "$OUT" 'publish_scrub: PASS packages/open_unreadable'
pass

case_name='scrub: refuses when the pubspec parser is missing'
mkdir -p "$TEST_ROOT/scrub-no-parser"
cp -f "$SCRUB" "$TEST_ROOT/scrub-no-parser/publish_scrub.sh"
cp -f "$ROOT/tool/publish_scrub.txt" \
  "$TEST_ROOT/scrub-no-parser/publish_scrub.txt"
for argument in packages/leonard_beta --all; do
  run_script "$REPO" "$TEST_ROOT/scrub-no-parser/publish_scrub.sh" "$argument"
  expect_status 66
  expect_line "$ERR" 'publish_scrub: FAIL helper:' pubspec_scalar.sh
  expect_empty "$OUT"
done
pass

case_name='refuses a package whose CHANGELOG names the register'
run_guard leonard_theta-v0.1.0
expect_status 1
expect_line "$ERR" 'publish_scrub: FAIL packages/leonard_theta/CHANGELOG.md:3:'
expect_line "$ERR" 'publish_guard: FAIL scrub:'
pass

case_name='refuses a package that names an ADR in lib'
run_guard leonard_kappa-v0.1.0
expect_status 1
expect_line "$ERR" \
  'publish_scrub: FAIL packages/leonard_kappa/lib/leonard_kappa.dart:1:'
expect_line "$ERR" 'publish_guard: FAIL scrub:'
pass

case_name='passes a package that mentions A2UI'
run_guard leonard_iota-v0.1.0
expect_status 0
expect_line "$OUT" 'publish_guard: ok scrub:'
expect_line "$OUT" 'publish_guard: PASS leonard_iota-v0.1.0'
expect_reads
pass

case_name='passes a clean package with near-miss words'
run_guard leonard_lambda-v0.1.0
expect_status 0
expect_line "$OUT" 'publish_guard: PASS leonard_lambda-v0.1.0'
expect_empty "$ERR"
pass

case_name='refuses a tag when the scrub script is missing'
mkdir -p "$TEST_ROOT/guard-alone/tool"
cp -f "$SCRIPT" "$TEST_ROOT/guard-alone/tool/publish_guard.sh"
cp -f "$PARSER" "$TEST_ROOT/guard-alone/tool/pubspec_scalar.sh"
run_script "$REPO" "$TEST_ROOT/guard-alone/tool/publish_guard.sh" \
  leonard_beta-v0.3.0 packages/leonard_beta
expect_status 1
expect_line "$ERR" 'publish_guard: FAIL scrub:' 'is missing'
expect_line "$OUT" 'publish_guard: ok changelog:'
pass

case_name='refuses a tag when the pubspec parser is missing'
mkdir -p "$TEST_ROOT/guard-no-parser/tool"
cp -f "$SCRIPT" "$TEST_ROOT/guard-no-parser/tool/publish_guard.sh"
run_script "$REPO" "$TEST_ROOT/guard-no-parser/tool/publish_guard.sh" \
  leonard_beta-v0.3.0 packages/leonard_beta
expect_status 69
expect_line "$ERR" 'publish_guard: FAIL tools:' pubspec_scalar.sh
expect_empty "$OUT"
expect_reads
pass

case_name='serves every pub.dev read from the fake curl'
cat "$TEST_ROOT"/logs/case-*.log >"$TEST_ROOT/all-reads.log"
case_log="$TEST_ROOT/all-reads.log"
[[ -s "$case_log" ]] || fail_case 'expected at least one pub.dev read'
while IFS= read -r url || [[ -n "$url" ]]; do
  [[ "$url" == "$PUB_DEV_PREFIX"* ]] ||
    fail_case "a read left pub.dev's package API: $url"
done <"$case_log"
pass

printf 'publish_guard_test: %s cases passed\n' "$passed"
