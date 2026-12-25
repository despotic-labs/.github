# CI Conventions

## Philosophy

- **Reusable workflows over copy-paste** — CI logic lives in `Despotic-Labs/.github`, not in each repo.
- **Minimal caller config** — sensible defaults mean most repos only specify what's different.
- **Predictable naming** — consistent step and job names simplify branch protection rules and debugging.

## Using Reusable Workflows

### Node.js CI

```yaml
# .github/workflows/ci.yml
name: CI

on:
  push:
    branches: [main]
  pull_request:
    branches: [main]

jobs:
  ci:
    uses: Despotic-Labs/.github/.github/workflows/node-ci.yml@main
    with:
      run_build: true
```

### Docker Build

```yaml
# .github/workflows/docker.yml
name: Docker

on:
  push:
    branches: [main]

jobs:
  build:
    uses: Despotic-Labs/.github/.github/workflows/docker-build.yml@main
    with:
      image_name: ghcr.io/despotic-labs/my-app
      push: true
    secrets:
      registry_username: ${{ github.actor }}
      registry_password: ${{ secrets.GITHUB_TOKEN }}
```

### Web and API Deploy

For a repo with a static Vite frontend in a pnpm workspace and, optionally, its own API. The frontend needs no Dockerfile or nginx config: `static-web/` supplies both.

```yaml
# .github/workflows/deploy.yml
name: Deploy

on:
  workflow_run:
    workflows: [CI]
    types: [completed]
    branches: [main]
  workflow_dispatch:

concurrency:
  group: deploy
  cancel-in-progress: false
  queue: max # never drop a waiting deploy

jobs:
  deploy:
    if: github.ref == 'refs/heads/main' && (github.event_name == 'workflow_dispatch' || (github.event.workflow_run.conclusion == 'success' && github.event.workflow_run.event == 'push'))
    permissions:
      contents: read
      packages: write
    uses: Despotic-Labs/.github/.github/workflows/web-api-deploy.yml@main
    with:
      ref: ${{ github.event.workflow_run.head_sha || github.sha }}
      web_package: "@my-app/web"
      api_dockerfile: apps/api/Dockerfile
    secrets:
      HOMELAB_DISPATCH_TOKEN: ${{ secrets.HOMELAB_DISPATCH_TOKEN }}
```

- The caller must grant `packages: write`, as above.
- Images are `ghcr.io/<owner>/<repo>/web` and `/api`, tagged `sha-<commit>`. Leave out `api_dockerfile` for a frontend without an API.
- The root `package.json` must pin pnpm in `packageManager`. The frontend's `build` script must write to `<web_dir>/dist`.
- Add a `.dockerignore` covering `.git`, `**/node_modules` and `**/dist`.
- `VITE_APP_VERSION` is set during the frontend build. Anything named `VITE_*` ends up in the public bundle, so never put a secret there.
- The API's Dockerfile is built from the repo root with the build args `BASE_REGISTRY` (prefix for Docker Hub images) and `APP_VERSION`. It must serve its routes under `/api`. Compile the version into the program: homelab-infra's `generic-app` chart overrides the `APP_VERSION` environment variable.
- A commit older than the deployed one is built but not promoted, so a late or re-run deploy can't replace a newer version. Roll back by reverting the tag commit in homelab-infra.
- Set `promote: false` until `apps/<app>` exists in homelab-infra.

### PR Title Validation

```yaml
# .github/workflows/pr-checks.yml
name: PR Checks

on:
  pull_request:
    types: [opened, edited, synchronize]

jobs:
  pr-checks:
    uses: Despotic-Labs/.github/.github/workflows/pr-checks.yml@main
```

## Naming Conventions

- **Workflow files**: kebab-case (e.g. `node-ci.yml`, `docker-build.yml`)
- **Job names**: short, descriptive (e.g. `ci`, `build`, `validate-title`)
- **Step names**: verb-prefixed kebab-case (e.g. `checkout-code`, `run-lint`, `setup-buildx`)

## Branch Strategy

- `main` is the default and protected branch.
- All changes go through pull requests.
- CI runs on push to `main` and on pull requests targeting `main`.

## Branch Protection Checks

When configuring required status checks, use these job names:

| Workflow | Check Name |
|----------|------------|
| `node-ci.yml` | `CI` |
| `docker-build.yml` | `Build` |
| `pr-checks.yml` | `Validate PR Title` |
