#!/usr/bin/env bash
# Checks the values api-deploy/plan.sh hands to the deploy workflow.
set -euo pipefail

plan="$(cd "$(dirname "$0")/.." && pwd)/plan.sh"
sha=0123456789abcdef0123456789abcdef01234567
failures=0

# run REPOSITORY REF APP
run() {
  REPOSITORY=$1 REF=$2 APP=$3 bash "$plan" 2>&1
}

# expect NAME WANT GOT
expect() {
  if [ "$2" = "$3" ]; then
    echo "ok   $1"
  else
    printf 'FAIL %s\n--- want\n%s\n--- got\n%s\n' "$1" "$2" "$3"
    failures=$((failures + 1))
  fi
}

# expect_rejected NAME WORD ARGS...
expect_rejected() {
  local name=$1 word=$2 out status=0
  shift 2
  out=$(run "$@") || status=$?
  if [ "$status" -eq 1 ] && [[ "$out" == *"$word"* ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: exit $status, output: $out"
    failures=$((failures + 1))
  fi
}

expect "capitals lowered" \
'image=ghcr.io/despotic-labs/reelve/api
cache=reelve-api
app=reelve' \
"$(run Despotic-Labs/Reelve "$sha" "" || true)"

expect "app named" \
'image=ghcr.io/despotic-labs/x/api
cache=x-api
app=other' \
"$(run despotic-labs/x "$sha" other || true)"

expect_rejected "branch name as ref" "ref must be" despotic-labs/x main ""
expect_rejected "short sha as ref" "ref must be" despotic-labs/x "${sha:0:7}" ""

[ "$failures" -eq 0 ] || exit 1
echo "PASS plan"
