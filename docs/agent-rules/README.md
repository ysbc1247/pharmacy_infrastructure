# Repository rule directory

Every section below is a binding part of the root working agreement. The initial
migration preserves the prior agreement byte for byte; `migration.json` records
that migration's source commit and section hashes, not a frozen policy version.
Future changes update the affected rule, root routing instructions and durable
implementation documentation together. The Git history preserves earlier text.

Paths in relocated rules remain repository-root-relative unless explicitly stated otherwise.

Read the root `AGENTS.md` first, then the applicable complete sections below.
Search this directory for every touched domain, QA ID, API, runtime and delivery
surface before editing. Read all matches; do not infer that a missing keyword
waives a cross-cutting rule. Read the architecture, quality and data-contract
sections for application changes, and CI/deployment/cleanup sections for tooling.
If applicability is unclear, expand the rule review before making the change.

| Scope or trigger | Binding rule |
| --- | --- |
| Permanent UAT retirement | [01-permanent-uat-retirement.md](01-permanent-uat-retirement.md) |
| Disposable QA data | [02-disposable-qa-data.md](02-disposable-qa-data.md) |
| Shared main/UAT task mode | [03-shared-main-uat-task-mode.md](03-shared-main-uat-task-mode.md) |
| Platform boundaries | [04-platform-boundaries.md](04-platform-boundaries.md) |
| The `<notion-task>` Command | [05-the-notion-task-command.md](05-the-notion-task-command.md) |
| Stacked pull request merge protocol | [06-stacked-pull-request-merge-protocol.md](06-stacked-pull-request-merge-protocol.md) |
| Terraform rules | [07-terraform-rules.md](07-terraform-rules.md) |
| Prototype application assumptions | [08-prototype-application-assumptions.md](08-prototype-application-assumptions.md) |
| Architecture documentation | [09-architecture-documentation.md](09-architecture-documentation.md) |
| Cost governance | [10-cost-governance.md](10-cost-governance.md) |
| Required validation | [11-required-validation.md](11-required-validation.md) |
| CI scheduling | [12-ci-scheduling.md](12-ci-scheduling.md) |
| UAT infrastructure boundary | [13-uat-infrastructure-boundary.md](13-uat-infrastructure-boundary.md) |
| Temporary Docker build cleanup | [14-temporary-docker-build-cleanup.md](14-temporary-docker-build-cleanup.md) |
| Host workload budget | [15-host-workload-budget.md](15-host-workload-budget.md) |
