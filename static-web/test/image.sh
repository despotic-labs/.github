#!/usr/bin/env bash
# Builds the fixture with the standard web Dockerfile and checks what it serves.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
image=static-web-test
work=$(mktemp -d)
container=""
cleanup() {
  [ -z "$container" ] || docker rm -f "$container" >/dev/null
  rm -rf "$work"
}
trap cleanup EXIT

docker buildx build --load -t "$image" \
  -f "$root/Dockerfile" \
  --build-context "static-web=$root" \
  --build-arg WEB_PACKAGE=@fixture/web \
  --build-arg VITE_APP_VERSION=sha-test \
  "$root/test/fixture"

# Same restrictions as the cluster: uid 101, read-only root, writable /tmp.
container=$(docker run -d --read-only --tmpfs /tmp --user 101 -p 127.0.0.1::8080 "$image")
base="http://$(docker port "$container" 8080/tcp | head -1)"

for _ in $(seq 1 50); do
  curl -fsS "$base/healthz" >/dev/null 2>&1 && break
  sleep 0.2
done

failures=0
fail() {
  echo "FAIL $1"
  failures=$((failures + 1))
}
header() { tr -d '\r' <"$work/headers" | grep -i "^$1:" || true; }

# check PATH STATUS: fetches PATH, then checks the status and security headers.
check() {
  path=$1
  local status
  status=$(curl -sS -o "$work/body" -D "$work/headers" -w '%{http_code}' "$base$path")
  [ "$status" = "$2" ] || fail "$path: status $status, want $2"
  [[ "$(header X-Content-Type-Options)" == *nosniff ]] || fail "$path: no nosniff"
  [[ "$(header Referrer-Policy)" == *same-origin ]] || fail "$path: no referrer policy"
  [[ "$(header X-Frame-Options)" == *DENY ]] || fail "$path: no frame options"
}
is_app() { grep -q '<main id="app">' "$work/body"; }

for page in / /index.html /some/deep/link /u/jane.doe; do
  check "$page" 200
  is_app || fail "$page: did not serve the app"
  [[ "$(header Cache-Control)" == *no-cache* ]] || fail "$page: may be cached"
done

check / 200
script=$(grep -oE '/assets/[^"]+\.js' "$work/body" | head -1)
[ -n "$script" ] || fail "/: no hashed script in the HTML"
check "$script" 200
cache=$(header Cache-Control)
[[ "$cache" == *max-age=31536000* && "$cache" == *immutable* ]] || fail "$script: not cached for a year"
grep -q 'sha-test' "$work/body" || fail "$script: version not baked in"
grep -q 'hello from the workspace package' "$work/body" || fail "$script: workspace package missing"

check /assets/missing.js 404
! is_app || fail "/assets/missing.js: served the app"
[[ "$(header Cache-Control)" != *immutable* ]] || fail "/assets/missing.js: 404 is cached for a year"

check /api/anything 404
! is_app || fail "/api/anything: served the app"

check /healthz 200
[ "$(cat "$work/body")" = ok ] || fail "/healthz: unexpected body"

[ "$failures" -eq 0 ] || { echo "$failures check(s) failed"; exit 1; }
echo "PASS static web image"
