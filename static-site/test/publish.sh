#!/usr/bin/env bash
# Runs static-site/publish.sh against a throwaway Garage. Needs docker, jq, git
# and a curl with --aws-sigv4.
set -euo pipefail

publish=$(cd "$(dirname "$0")/.." && pwd)/publish.sh
garage=static-site-test-$$
work=$(mktemp -d)
failures=0
cleanup() {
  docker rm -f "$garage" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

# --- Garage with one site, a CI key and a read-only key -------------------------
cat >"$work/garage.toml" <<'TOML'
metadata_dir = "/tmp/meta"
data_dir = "/tmp/data"
db_engine = "lmdb"
replication_factor = 1
rpc_bind_addr = "[::]:3901"
rpc_public_addr = "127.0.0.1:3901"
rpc_secret = "0000000000000000000000000000000000000000000000000000000000000001"
[s3_api]
s3_region = "garage"
api_bind_addr = "[::]:3900"
[admin]
api_bind_addr = "[::]:3903"
admin_token = "test"
TOML
chmod 755 "$work"; chmod 644 "$work/garage.toml"
docker run -d --name "$garage" -v "$work/garage.toml:/etc/garage.toml:ro" \
  -p 127.0.0.1::3900 -p 127.0.0.1::3903 dxflrs/garage:v2.6.0 >/dev/null
for _ in $(seq 40); do docker exec "$garage" /garage status >/dev/null 2>&1 && break; sleep 0.5; done
node=$(docker exec "$garage" /garage node id -q 2>/dev/null | cut -d@ -f1)
docker exec "$garage" /garage layout assign -z test -c 1G "$node" >/dev/null 2>&1
docker exec "$garage" /garage layout apply --version 1 >/dev/null 2>&1
S3_ENDPOINT=http://$(docker port "$garage" 3900 | head -1)
admin_addr=$(docker port "$garage" 3903 | head -1)
admin() { # CALL BODY
  curl -sS --fail-with-body --retry 10 --retry-delay 1 --retry-all-errors \
    -H 'Authorization: Bearer test' -H 'Content-Type: application/json' \
    -d "$2" "http://$admin_addr/v2/$1"
}
bucket_id=$(admin CreateBucket '{"globalAlias":"site"}' | jq -r .id)
new_key() { # NAME CAN_WRITE → "id secret"
  local key
  key=$(admin CreateKey "{\"name\":\"$1\"}")
  admin AllowBucketKey "{\"bucketId\":\"$bucket_id\",\"accessKeyId\":\"$(jq -r .accessKeyId <<<"$key")\",\"permissions\":{\"read\":true,\"write\":$2,\"owner\":false}}" >/dev/null
  jq -r '.accessKeyId + " " + .secretAccessKey' <<<"$key"
}
read -r ci_id ci_secret <<<"$(new_key ci true)"
read -r ro_id ro_secret <<<"$(new_key read-only false)"

# --- an app repo with two commits, and a build of each --------------------------
repo=$work/repo
git init -q -b main "$repo"
commit() {
  git -C "$repo" -c user.name=test -c user.email=test@example.com commit -q --allow-empty -m "$1"
  git -C "$repo" rev-parse HEAD
}
old=$(commit old) new=$(commit new)
unknown=0123456789abcdef0123456789abcdef01234567
build() { # NAME
  mkdir -p "$work/$1/assets"
  echo "page $1" >"$work/$1/index.html"
  echo "script $1" >"$work/$1/assets/app-$1.js"
  echo "<svg/>" >"$work/$1/favicon.svg"
}
build old; build new; build bad-name; build no-index
echo x >"$work/bad-name/assets/a b.js"
rm "$work/no-index/index.html"

# --- helpers ----------------------------------------------------------------------
status=0 out=
run() { # COMMAND REF [DIST] ; honours KEY_ID, KEY_SECRET and ENDPOINT
  status=0
  out=$(cd "$repo" && SITE=site REF=$2 DIST=${3:+$work/$3} S3_ENDPOINT=${ENDPOINT:-$S3_ENDPOINT} \
    AWS_ACCESS_KEY_ID=${KEY_ID:-$ci_id} AWS_SECRET_ACCESS_KEY=${KEY_SECRET:-$ci_secret} \
    bash "$publish" "$1" 2>&1) || status=$?
}
get() { # KEY → body; headers in $work/headers
  curl -sS --fail -D "$work/headers" --aws-sigv4 aws:amz:garage:s3 -u "$ci_id:$ci_secret" \
    "$S3_ENDPOINT/site/$1" 2>/dev/null || echo "(missing)"
}
header() { tr -d '\r' <"$work/headers" | sed -n "s/^$1: //Ip"; }
# expect NAME WANT GOT
expect() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else
    echo "FAIL $1: want '$2', got '$3'"; [ -z "$out" ] || sed 's/^/     | /' <<<"$out"
    failures=$((failures + 1))
  fi
}
live() { echo "$(get index.html) $(get version.txt)"; }

# --- cases ------------------------------------------------------------------------
run deploy "$old" no-index; expect "build without index.html is refused" "1 (missing)" "$status $(get favicon.svg)"
run deploy "$old" bad-name; expect "unsafe file name is refused" "1 (missing)" "$status $(get favicon.svg)"
KEY_ID=$ro_id KEY_SECRET=$ro_secret run deploy "$old" old; expect "failed first deploy publishes nothing" "1 (missing) (missing)" "$status $(live)"

run deploy "$old" old
expect "first deploy" "0 page old $old" "$status $(live)"
expect "release is kept" "page old" "$(get "releases/$old/index.html")"
get assets/app-old.js >/dev/null
expect "asset headers" "text/javascript|public, max-age=31536000, immutable" "$(header content-type)|$(header cache-control)"
get index.html >/dev/null
expect "page headers" "text/html|no-cache" "$(header content-type)|$(header cache-control)"
get favicon.svg >/dev/null
expect "other file headers" "image/svg+xml|no-cache" "$(header content-type)|$(header cache-control)"

KEY_ID=$ro_id KEY_SECRET=$ro_secret run deploy "$new" new; expect "failed upload leaves the live page" "1 page old $old" "$status $(live)"
ENDPOINT=http://127.0.0.1:1 run deploy "$new" new; expect "unreachable storage fails" 1 "$status"
run deploy main new; expect "branch name as ref is refused" "1 page old $old" "$status $(live)"

run deploy "$new" new; expect "newer deploy" "0 page new $new" "$status $(live)"
expect "old assets stay" "script old" "$(get assets/app-old.js)"
run deploy "$old" old; expect "older deploy is skipped" "0 page new $new" "$status $(live)"
expect "and says so" yes "$(grep -q '::warning::' <<<"$out" && echo yes || echo no)"
run deploy "$new" new; expect "same commit again" "0 page new $new" "$status $(live)"

run rollback "$unknown"; expect "rollback to an unknown release fails" "1 page new $new" "$status $(live)"
run rollback "$old"; expect "rollback" "0 page old $old" "$status $(live)"
get index.html >/dev/null; expect "headers after rollback" "text/html|no-cache" "$(header content-type)|$(header cache-control)"
run deploy "$new" new; expect "deploy after a rollback" "0 page new $new" "$status $(live)"

expect "secret is never printed" no "$(grep -qF "$ci_secret" <<<"$out" && echo yes || echo no)"

[ "$failures" -eq 0 ] || exit 1
echo "PASS publish"
