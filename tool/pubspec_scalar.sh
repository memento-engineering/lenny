#!/usr/bin/env bash
# Reads the top-level scalars of a pubspec. publish_guard.sh and
# publish_scrub.sh, beside this file, source it, so both read a field by the
# same rules. It only defines functions: it sets no shell option and runs no
# command when sourced.
#
# Runs under the bash 3.2 macOS ships: no mapfile, associative arrays or
# case-folding expansions.

# Drops leading and trailing whitespace from $1.
trim() {
  local value="$1"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "$value"
}

# Drops one pair of surrounding single or double quotes from $1.
unquote() {
  local value="$1"
  if [[ ${#value} -ge 2 ]]; then
    if [[ "$value" == \"*\" || "$value" == \'*\' ]]; then
      value="${value:1:${#value}-2}"
    fi
  fi
  printf '%s' "$value"
}

# Prints the value of the first line of pubspec $1 starting `$2:`, without
# surrounding whitespace, a trailing ` #` comment or one pair of quotes.
# Prints nothing when no such line exists.
read_scalar() {
  local file="$1" field="$2" line value
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" == "$field:"* ]]; then
      value="${line#"$field:"}"
      value="${value%% #*}"
      value="$(trim "$value")"
      unquote "$value"
      return 0
    fi
  done <"$file"
  return 0
}
