# Despotic-Labs/.github

Shared CI/CD workflows, composite actions, and organization profile for the Despotic-Labs GitHub organization.

## Quick Start

Add a workflow to your repo that calls a reusable workflow:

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
```

## Reusable Workflows

| Workflow | Description | Key Inputs |
|----------|-------------|------------|
| [`node-ci.yml`](.github/workflows/node-ci.yml) | Node.js CI (lint, typecheck, test, build) | `node_version`, `run_lint`, `run_build`, `runs_on` |
| [`docker-build.yml`](.github/workflows/docker-build.yml) | Docker image build and optional push | `image_name`, `push`, `runs_on` |
| [`pr-checks.yml`](.github/workflows/pr-checks.yml) | PR title validation (conventional commits) | `title_pattern`, `max_length` |
| [`static-site-deploy.yml`](.github/workflows/static-site-deploy.yml) | Build a static Vite frontend and publish it to its Garage bucket | `ref`, `web_package`, `rollback_to` |
| [`api-deploy.yml`](.github/workflows/api-deploy.yml) | Build an API image, then deploy it to the homelab | `ref`, `api_dockerfile`, `promote` |
| [`web-api-deploy.yml`](.github/workflows/web-api-deploy.yml) | Being removed: use the two above | `ref`, `web_package`, `api_dockerfile`, `promote` |

## Composite Actions

| Action | Description | Inputs |
|--------|-------------|--------|
| [`setup-node-pnpm`](actions/setup-node-pnpm/action.yml) | Setup Node.js + pnpm and install dependencies | `node_version`, `package_manager`, `working_directory` |

## Structure

```
.github/workflows/     # reusable workflows
actions/               # composite actions
static-site/           # publish script (used by static-site-deploy)
api-deploy/            # deploy scripts (used by api-deploy)
static-web/            # standard image for static frontends (used by web-api-deploy)
docs/                  # CI conventions and runner strategy
profile/               # org profile (renders on github.com/despotic-labs)
```

## Documentation

- [CI Conventions](docs/ci-conventions.md) — workflow usage, naming conventions, branch protection
- [Runner Strategy](docs/runner-strategy.md) — current setup and self-hosted migration plan
