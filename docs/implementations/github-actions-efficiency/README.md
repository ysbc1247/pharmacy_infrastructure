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
