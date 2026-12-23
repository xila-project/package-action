#!/usr/bin/env bash
# Check the entry of a package against a registry with the package policy of the official
# registry, `hybrid-required`. The registry is new and has throwaway keys. It must accept a
# package key of the hybrid suite and refuse an ed25519 key.
#
# usage: tests/registry.sh <xila-package> <package.xpk> <registry-entry.json> <suite>
set -euo pipefail

xila_package="$1"
package="$2"
entry="$3"
suite="$4"

work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
registry="$work/registry"
keys="$work/keys"
"$xila_package" registry init "$registry" "$keys"

# `registry init` accepts the two suites, so write the next root with the strict policy.
mkdir "$registry/roots"
mv "$registry/root.json" "$registry/roots/1.json"
mv "$registry/root.json.sig" "$registry/roots/1.json.sig"
"$xila_package" registry root "$keys/root.seed" root "$keys/repository.pub" repository 2 \
  "$registry/root.json" --package-policy hybrid-required

name="$(jq --raw-output .name "$entry")"
version="$(jq --raw-output .version "$entry")"
directory="$registry/packages/${name//.//}"
mkdir -p "$directory"
cp "$entry" "$directory/$version.json"
test "$(jq .format_version "$entry")" = 5
"$xila_package" registry check "$registry" --archives "$(dirname "$package")"

sign() {
  "$xila_package" registry sign "$registry" "$registry/root.pub" "$keys/repository.seed" "$work/site"
}

if [[ "$suite" == ed25519 ]]; then
  if output="$(sign 2>&1)"; then
    echo "FAIL: a registry that requires the hybrid suite accepted an ed25519 package key"
    exit 1
  fi
  grep --quiet "not authorized" <<< "$output" || { echo "FAIL: refused for another reason: $output"; exit 1; }
  echo "ok: an ed25519 package key is refused"
else
  sign
  "$xila_package" registry verify-signed "$work/site" "$registry/root.pub"
  echo "ok: the package is accepted"
fi
