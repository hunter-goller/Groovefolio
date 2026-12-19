#!/usr/bin/env bash
# Checks pubspec.yaml's version against an earlier commit or tag.
#
#   tool/check_version.sh <ref>            For a pull request: the version code
#                                          (after "+") may not go down, and must
#                                          go up if the version name changes.
#   tool/check_version.sh --release <ref>  For a release tag: the version code
#                                          must be higher than <ref>'s, because
#                                          Google Play rejects an upload whose
#                                          version code it has seen before.
#
# Prints the result; exits 1 if the version is wrong.
set -euo pipefail

release=false
if [[ "${1:-}" == "--release" ]]; then
  release=true
  shift
fi
ref="${1:?usage: tool/check_version.sh [--release] <git-ref>}"

parse() { # stdin: pubspec.yaml -> "name code"
  local line version
  line="$(grep -E '^version:' | head -1 || true)"
  version="$(echo "${line#version:}" | tr -d '[:space:]')"
  if ! [[ "$version" =~ ^([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)$ ]]; then
    echo "pubspec.yaml version must look like 1.2.3+45, found '$version'." >&2
    return 1
  fi
  echo "${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
}

read -r name code < <(parse < pubspec.yaml) || exit 1
if ! earlier="$(git show "$ref:pubspec.yaml" 2>/dev/null)" ||
  ! old="$(parse <<< "$earlier" 2>/dev/null)"; then
  echo "No earlier version to compare with at $ref; $name+$code is fine."
  exit 0
fi
read -r old_name old_code <<< "$old"

if $release; then
  if (( code <= old_code )); then
    echo "Version code $code isn't higher than $old_code, released as $old_name ($ref)."
    echo "Google Play rejects a version code it has already seen. Set 'version:'"
    echo "in pubspec.yaml to $name+$((old_code + 1)) or higher, merge, then tag again."
    exit 1
  fi
  echo "Version $name+$code follows $old_name+$old_code ($ref)."
  exit 0
fi

if (( code < old_code )); then
  echo "Version code went down: $old_code -> $code. It must never go down;"
  echo "Google Play only accepts higher version codes."
  exit 1
fi
if [[ "$name" != "$old_name" ]] && (( code == old_code )); then
  echo "Version name changed ($old_name -> $name) but the version code stayed $code."
  echo "Raise the number after '+' too, for example $name+$((code + 1))."
  exit 1
fi
echo "Version $name+$code is fine (was $old_name+$old_code)."
