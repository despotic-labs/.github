#!/usr/bin/env bash
# Publishes a static site to its Garage bucket. Used by
# .github/workflows/static-site-deploy.yml.
#
#   publish.sh deploy     upload DIST as commit REF and make it live
#   publish.sh rollback   make the kept release REF live again
#
# Reads SITE (the bucket), REF, S3_ENDPOINT, AWS_ACCESS_KEY_ID and
# AWS_SECRET_ACCESS_KEY; deploy also reads DIST and runs in a full clone of the
# app. Prints published=true or false for GITHUB_OUTPUT; the rest goes to stderr.
#
# index.html goes up after everything it needs, so a deploy that fails partway
# leaves the live page as it was. Old files are never deleted: open tabs still
# load their chunks, and rollback only has to put an old index.html back.
set -euo pipefail

export IMMUTABLE='public, max-age=31536000, immutable'
die() { echo "::error::$*" >&2; exit 1; }

[[ "$REF" =~ ^[0-9a-f]{40}$ ]] || die "ref must be a full 40-character commit SHA, got '$REF'"
[[ "$SITE" =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "invalid site name '$SITE'"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# A config file keeps the key out of the process list.
export BUCKET_URL="$S3_ENDPOINT/$SITE" CURL_CONFIG="$work/curl"
(umask 077 && printf 'user = "%s:%s"\naws-sigv4 = "aws:amz:garage:s3"\n' \
  "$AWS_ACCESS_KEY_ID" "$AWS_SECRET_ACCESS_KEY" >"$CURL_CONFIG")

content_type() {
  case "$1" in
    *.html) echo text/html ;;
    *.js | *.mjs) echo text/javascript ;;
    *.css) echo text/css ;;
    *.json | *.map) echo application/json ;;
    *.webmanifest) echo application/manifest+json ;;
    *.wasm) echo application/wasm ;;
    *.svg) echo image/svg+xml ;;
    *.png) echo image/png ;;
    *.jpg | *.jpeg) echo image/jpeg ;;
    *.gif) echo image/gif ;;
    *.webp) echo image/webp ;;
    *.avif) echo image/avif ;;
    *.ico) echo image/x-icon ;;
    *.woff2) echo font/woff2 ;;
    *.woff) echo font/woff ;;
    *.ttf) echo font/ttf ;;
    *.txt) echo text/plain ;;
    *.md) echo text/markdown ;;
    *.xml) echo application/xml ;;
    *.pdf) echo application/pdf ;;
    *.mp4) echo video/mp4 ;;
    *.webm) echo video/webm ;;
    *)
      echo "::warning::unknown file type, browsers may not load it: $1" >&2
      echo application/octet-stream
      ;;
  esac
}

put() { # FILE KEY CACHE_CONTROL
  local type sum
  type=$(content_type "$2")
  sum=$(sha256sum "$1" | cut -d' ' -f1)
  curl -K "$CURL_CONFIG" --silent --show-error --fail-with-body --retry 3 --max-time 120 \
    -H "Content-Type: $type" -H "Cache-Control: $3" -H "x-amz-content-sha256: $sum" \
    --upload-file "$1" "$BUCKET_URL/$2" >&2
}
export -f content_type put

# Uploads the DIST-relative paths on stdin, 8 at a time.
put_all() { # CACHE_CONTROL
  CACHE_CONTROL=$1 xargs -P 8 -I '{}' bash -c 'put "$DIST/$1" "$1" "$CACHE_CONTROL"' _ '{}' ||
    die "upload failed; the live page is unchanged"
}

# Only a 404 means the object doesn't exist. Taking any other failure for that
# could replace a newer version.
get() { # KEY FILE → 0 found, 1 not found
  local code
  code=$(curl -K "$CURL_CONFIG" --silent --show-error --retry 3 --max-time 30 \
    -o "$2" -w '%{http_code}' "$BUCKET_URL/$1") || die "can't read $1 from storage"
  case "$code" in
    200) ;;
    404) return 1 ;;
    *) die "can't read $1 from storage: HTTP $code" ;;
  esac
}

go_live() { # INDEX_FILE
  put "$1" index.html no-cache
  echo "$REF" >"$work/version.txt"
  put "$work/version.txt" version.txt no-cache
  echo "$SITE is now at $REF" >&2
  echo "published=true"
}

deploy() {
  local files unsafe live
  export DIST
  [ -f "$DIST/index.html" ] || die "no index.html in $DIST"
  files=$(cd "$DIST" && find . -type f | sed 's|^\./||')
  if unsafe=$(grep -Ev '^[A-Za-z0-9._/-]+$' <<<"$files"); then
    die "file names may only use letters, digits, '.', '_', '-': $unsafe"
  fi

  # Deploys can finish out of order and old runs can be re-run.
  if get version.txt "$work/live"; then
    live=$(cat "$work/live")
    if [ "$live" != "$REF" ] && git cat-file -e "$live^{commit}" 2>/dev/null &&
      git merge-base --is-ancestor "$REF" "$live"; then
      echo "::warning::Not publishing $REF: the newer $live is already live. To go back, run the workflow with rollback_to." >&2
      echo "published=false"
      return
    fi
  fi

  if grep -q '^assets/' <<<"$files"; then
    grep '^assets/' <<<"$files" | put_all "$IMMUTABLE"
  fi
  if grep -Evq '^(assets/.*|index\.html|version\.txt|releases/.*)$' <<<"$files"; then
    grep -Ev '^(assets/.*|index\.html|version\.txt|releases/.*)$' <<<"$files" | put_all no-cache
  fi
  put "$DIST/index.html" "releases/$REF/index.html" no-cache
  go_live "$DIST/index.html"
}

rollback() {
  get "releases/$REF/index.html" "$work/index.html" || die "$SITE has no release $REF"
  go_live "$work/index.html"
}

case "${1:-}" in
  deploy | rollback) "$1" ;;
  *) die "usage: publish.sh deploy|rollback" ;;
esac
