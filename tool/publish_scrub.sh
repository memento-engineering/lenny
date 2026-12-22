#!/usr/bin/env bash
# Refuses package text that carries an internal reference, before it can ship
# to pub.dev (lenny#the-publish-guard-refuses-internal-references-in-package-
# text).
#
#   publish_scrub.sh <package directory>
#   publish_scrub.sh --all
#
# Greps the package's README.md, CHANGELOG.md, lib/ and example/, whichever
# exist, ignoring case, for the extended regular expressions in
# publish_scrub.txt beside this script, one per line. That file takes no
# comment and no empty line: an empty pattern matches every line.
#
# `--all`, run from the repository root, scrubs every publishable package: a
# directory one level under packages/ or grid_assets/ whose pubspec.yaml's
# publish_to value, read by pubspec_scalar.sh beside this script, is not
# exactly `none`.
#
# A clean package prints `publish_scrub: PASS <directory>` to stdout. Each
# matched line prints `publish_scrub: FAIL <file>:<line>:<text>` to stderr. A
# package that cannot be read fails (fail closed).
#
# Exit: 0 every package is clean; 1 a package matched or could not be read, or
# --all found no publishable package; 64 usage or no such directory; 66 the
# pattern file or pubspec_scalar.sh cannot be read.
#
# Runs under the bash 3.2 and BSD grep macOS ships: no mapfile, associative
# arrays or case-folding expansions, and no `\b` in a pattern.
set -euo pipefail

if [[ $# -ne 1 || -z "$1" ]]; then
  printf 'usage: publish_scrub.sh <package directory> | --all\n' >&2
  exit 64
fi

if [[ "$1" != --all && ! -d "$1" ]]; then
  printf 'publish_scrub: FAIL usage: no directory %s\n' "$1" >&2
  exit 64
fi

patterns="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/publish_scrub.txt"
# An empty pattern file would match nothing and pass everything.
if [[ ! -f "$patterns" || ! -r "$patterns" || ! -s "$patterns" ]]; then
  printf 'publish_scrub: FAIL patterns: cannot read %s\n' "$patterns" >&2
  exit 66
fi

scalar_parser="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/pubspec_scalar.sh"
if [[ ! -f "$scalar_parser" || ! -r "$scalar_parser" ]]; then
  printf 'publish_scrub: FAIL helper: cannot read %s\n' "$scalar_parser" >&2
  exit 66
fi
source "$scalar_parser"

# Scrubs package directory $1. Returns 1 when it matched or could not be read.
scrub() {
  local dir="$1" target matches line grep_status=0
  while [[ "$dir" == */ && "$dir" != / ]]; do
    dir="${dir%/}"
  done

  local targets=()
  for target in README.md CHANGELOG.md lib example; do
    if [[ -e "$dir/$target" ]]; then
      targets+=("$dir/$target")
    fi
  done

  # A package with none of the four ships no text this reads. The excluded
  # directories hold a local build's generated output, not tracked text.
  if [[ ${#targets[@]} -gt 0 ]]; then
    matches="$(grep -E -i -n -H -I -r \
      --exclude-dir=.dart_tool --exclude-dir=build --exclude-dir=.git \
      -f "$patterns" -- "${targets[@]}")" || grep_status=$?
  else
    grep_status=1
  fi

  case "$grep_status" in
    1)
      printf 'publish_scrub: PASS %s\n' "$dir"
      return 0
      ;;
    0)
      printf '%s\n' "$matches" | while IFS= read -r line; do
        printf 'publish_scrub: FAIL %s\n' "$line" >&2
      done
      printf 'publish_scrub: FAIL %s: carries internal references\n' \
        "$dir" >&2
      return 1
      ;;
    *)
      printf 'publish_scrub: FAIL %s: grep could not read it\n' "$dir" >&2
      return 1
      ;;
  esac
}

if [[ "$1" != --all ]]; then
  scrub "$1" || exit 1
  exit 0
fi

failed=0
found=0
for package in packages/*/ grid_assets/*/; do
  pubspec="${package}pubspec.yaml"
  [[ -f "$pubspec" ]] || continue
  if [[ "$(read_scalar "$pubspec" publish_to)" == none ]]; then
    continue
  fi
  found=$((found + 1))
  scrub "$package" || failed=1
done

if [[ "$found" -eq 0 ]]; then
  printf 'publish_scrub: FAIL --all: %s\n' \
    'no publishable package under packages/ or grid_assets/' >&2
  exit 1
fi
exit "$failed"
