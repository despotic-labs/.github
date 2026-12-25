#!/usr/bin/env bash
# The job that can read the upload key must not run the app's code: every step of
# a job with `id-token: write` can log in to OpenBao, npm packages included.
set -euo pipefail

python3 - "$(cd "$(dirname "$0")/../.." && pwd)/.github/workflows/static-site-deploy.yml" <<'PY'
import re, sys, yaml

jobs = yaml.safe_load(open(sys.argv[1]))["jobs"]
app_code = re.compile(r"\b(pnpm|npm|npx|yarn|corepack|node)\b|setup-", re.I)
failures = []

def app_steps(job):
    return [s.get("name", "?") for s in job["steps"] if app_code.search(f"{s.get('uses', '')} {s.get('run', '')}")]

def can_log_in(job):
    return job.get("permissions", {}).get("id-token") == "write"

for name, job in jobs.items():
    if "permissions" not in job:
        failures.append(f"{name}: no permissions, so it gets everything the caller granted")
    if can_log_in(job) and app_steps(job):
        failures.append(f"{name}: can read the upload key, but runs {', '.join(app_steps(job))}")
if not any(can_log_in(j) for j in jobs.values()) or not any(app_steps(j) for j in jobs.values()):
    failures.append("expected one job that builds and one that logs in")

for f in failures:
    print("FAIL", f)
sys.exit(bool(failures))
PY
echo "PASS isolation"
