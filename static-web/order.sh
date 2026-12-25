#!/usr/bin/env bash
# Decides whether .github/workflows/web-api-deploy.yml may promote REF. Deploys
# can finish out of order and old runs can be re-run, so a commit that is an
# ancestor of the deployed one is skipped. Run it in a full clone of the app;
# VALUES is the app's current values.yaml. Prints a GITHUB_OUTPUT line.
set -euo pipefail

for deployed in $(sed -nE 's/^[[:space:]]*tag:[[:space:]]*"?sha-([0-9a-f]{40})"?[[:space:]]*$/\1/p' "$VALUES" | sort -u); do
  # A tag from outside this history, such as a placeholder, can't be compared.
  git cat-file -e "$deployed^{commit}" 2>/dev/null || continue
  if [ "$deployed" != "$REF" ] && git merge-base --is-ancestor "$REF" "$deployed"; then
    echo "::warning::Not promoting $REF: the newer $deployed is already deployed. To roll back, revert the tag commit in homelab-infra." >&2
    echo "promote=false"
    exit 0
  fi
done
echo "promote=true"
