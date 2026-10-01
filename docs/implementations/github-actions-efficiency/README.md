# GitHub Actions efficiency and reliability

Audit: 2026-09-07 (Asia/Seoul).

## Evidence

Run 34106177433 passed in 144s; provider initialization took 21s and 22s. Run 33400000093 had a long runner setup delay, checkout authentication failure, and scanner cancellation. Current runner was online and idle at inspection; caching cannot fix an offline or suspended runner.

## CI decision

Use a repository-scoped persistent Terraform provider cache under the runner tool cache; create it before initialization and use `-lockfile=readonly` in CI. Never cache Terraform state, plans, credentials or the working `.terraform` directories. Persistent download caches avoid repeated archive transfers while lockfiles still control installed versions. Main-only triggers and documentation exclusions remain in force. Dedicated runner labels and security failure thresholds are unchanged.

## Validation

All repository workflows passed local actionlint (including embedded shell) and `git diff --check`. No runtime reduction is claimed until a new run measures it.

## Operator workflow decision

Keep Terraform plan and typed-confirmation apply dispatches on trusted main. Reuse the repository provider download cache with read-only lockfiles; retain protected environments, OIDC, state locking and exact saved-plan apply. Do not work around a runner setup/authentication failure by granting broader credentials, changing runner labels, or blindly retrying an apply.

## Verified result — 2026-09-08 KST

Infrastructure CI passed, including TFLint and Trivy. Local format, readonly-lock initialization, validate, 2 bootstrap tests, 4 prototype tests, shell syntax, shellcheck and tunnel regression tests passed. No live Terraform plan/apply or tunnel connection was invoked. Run: https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/34136518006. These are individual observations, not guaranteed runtime bounds.

## Temporary Docker builder cleanup — 2026-10-01 KST

Temporary BuildKit containers must be removed after a job succeeds, fails, or is cancelled. Keep `cleanup: true` explicit on the pinned `docker/setup-buildx-action` invocation. Local temporary builders require an exit/signal trap or equivalent `finally` cleanup registered before creation; reconcile task-owned leftovers after a forced interruption only after confirming they are inactive.

The UAT operator previously recursively deleted its isolated `DOCKER_CONFIG` in its final ordinary step. The pinned action removes its builder in a later post step, but first checks whether that builder exists in the local configuration. Removing the metadata early made the builder appear absent while its container continued running. This ordering was reproduced locally with a disposable builder. See the [pinned action's post implementation](https://github.com/docker/setup-buildx-action/blob/bb05f3f5519dd87d3ba754cc423b652a5edd6d2c/src/main.ts#L208).

Remove only the job-scoped `config.json` registry credential file in the ordinary `always()` step. Keep the configuration directory, CLI plugin, and Buildx metadata until the action performs builder removal. The configuration directory remains under `RUNNER_TEMP` for runner-managed temporary-file cleanup. Let the action own builder deletion rather than duplicate its lifecycle or apply a global Docker prune. Its normal temporary-builder cleanup also removes that builder's cache volume; intentionally shared builders and unrelated persistent volumes are outside this cleanup.

Validation: all infrastructure workflows passed local actionlint and `git diff --check`. A real disposable-builder test reproduced the old metadata-loss failure, executed the UAT operator credential-cleanup body, and verified that later Buildx removal deleted the probe container and its cache volume. The probe's `finally` cleanup left no test builder behind. Terraform format, backend-disabled readonly-lock initialization and validation, 2 bootstrap tests, 21 prototype tests, TFLint, tunnel shell/regression checks, and both HIGH/CRITICAL Trivy configuration scans passed. No live Terraform plan/apply, tunnel connection, UAT operation, or workflow dispatch was performed; merged-main job cleanup remains unverified.

When running an operator build, verify its final builder-removal result before reporting cleanup complete. If cleanup was interrupted or failed, inspect the exact task-owned builder and active build state before retrying scoped removal; preserve unrelated builds, application services, and database volumes.
