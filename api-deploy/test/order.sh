#!/usr/bin/env bash
# Checks that api-deploy/order.sh only skips commits older than the deployed one.
set -euo pipefail

order="$(cd "$(dirname "$0")/.." && pwd)/order.sh"
repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT
cd "$repo"
git init -q -b main
commit() {
  git -c user.name=test -c user.email=test@example.com commit -q --allow-empty -m "$1"
  git rev-parse HEAD
}
old=$(commit old)
new=$(commit new)
git checkout -q -b side "$old"
side=$(commit side)
unknown=0000000000000000000000000000000000000000
failures=0

# expect NAME WANT REF VALUES_YAML
expect() {
  local out status=0
  printf '%b' "$4" >values.yaml
  out=$(REF=$3 VALUES=values.yaml bash "$order" 2>/dev/null) || status=$?
  if [ "$status" -eq 0 ] && [ "$out" = "promote=$2" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: exit $status, want promote=$2, got '$out'"
    failures=$((failures + 1))
  fi
}

both() { printf 'web:\\n  image:\\n    tag: "sha-%s"\\napi:\\n  image:\\n    tag: "sha-%s"\\n' "$1" "$2"; }

expect "newer than deployed" true "$new" "$(both "$old" "$old")"
expect "older than deployed" false "$old" "$(both "$new" "$new")"
expect "older than one of the two" false "$old" "$(both "$old" "$new")"
expect "same as deployed" true "$new" "$(both "$new" "$new")"
expect "deployed commit unknown" true "$new" "$(both "$unknown" "$unknown")"
expect "tag isn't a commit" true "$new" 'image:\n  tag: "1.2.3"\n'
expect "no tag" true "$new" 'image: {}\n'
expect "deployed commit on another branch" true "$side" "$(both "$new" "$new")"

[ "$failures" -eq 0 ] || exit 1
echo "PASS order"
