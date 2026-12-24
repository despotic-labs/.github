#!/usr/bin/env bash
# Works out names and images for .github/workflows/web-api-deploy.yml. Reads
# REPOSITORY, REF, APP and API_DOCKERFILE; prints GITHUB_OUTPUT lines.
set -euo pipefail

# The tag is built from the ref, so a branch name or short SHA would promote a
# tag that is ambiguous or changes meaning later.
if [[ ! "$REF" =~ ^[0-9a-f]{40}$ ]]; then
  echo "ref must be a full 40-character commit SHA, got '$REF'" >&2
  exit 1
fi

# Image names can't contain capitals; GitHub owner and repo names can.
repository=$(tr '[:upper:]' '[:lower:]' <<<"$REPOSITORY")
repo=${repository#*/}

matrix='["web"]'
[ -z "${API_DOCKERFILE:-}" ] || matrix='["web","api"]'

echo "images=ghcr.io/$repository"
echo "cache=$repo"
echo "app=${APP:-$repo}"
echo "matrix=$matrix"
