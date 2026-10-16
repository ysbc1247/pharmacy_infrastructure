## CI scheduling

- Run automatic CI only for pushes to `main`; do not add pull-request or task-branch triggers. Skip changes limited to Markdown or `docs/`. Keep manual dispatch for deliberate diagnosis.
- Use proportionate local validation before merging. Missing PR CI is expected under this policy; do not repeatedly dispatch checks while assembling or integrating a stack. After the final main merge, inspect its CI and fix any failure immediately on a scoped follow-up branch. Preserve SHA-guarded merge commits and the immediate-parent stack order.
- Automatic application delivery inherits the CI documentation-only exclusions through successful main-push CI completion. Manual release, store submission and Terraform operations retain their separate triggers and authorization boundaries.

- Use a repository-scoped persistent Terraform provider cache under the runner tool cache; create it before initialization and use `-lockfile=readonly` in CI. Never cache Terraform state, plans, credentials or the working `.terraform` directories.

- Keep Terraform plan and typed-confirmation apply dispatches on trusted main. Reuse the repository provider download cache with read-only lockfiles; retain protected environments, OIDC, state locking and exact saved-plan apply.
- Do not work around a runner setup/authentication failure by granting broader credentials, changing runner labels, or blindly retrying an apply.

