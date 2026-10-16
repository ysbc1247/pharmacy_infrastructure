# Repository working agreement

This compact entry point routes to binding rules in [docs/agent-rules](docs/agent-rules/README.md).
Detailed rules were relocated without deleting or weakening them. Follow explicit
user instructions when they override repository guidance.

## Always apply

- Answer in English unless requested otherwise. Prefix every shell command with `rtk`.
- Inspect the current branch and working tree; preserve unrelated changes, private evidence and credentials.
- Start repository changes on a task branch from fresh main, or the completed parent for follow-on work. Never commit directly to main.
- Classify simple versus multi-step work before editing. Use dependency-ordered stacks for substantial cross-layer work; each child targets its immediate parent. Separate coherent implementation layers into commits.
- Merge only when requested. Inspect all task PR checks and dependencies first. Merge tip into parent with merge commits and a freshly read full head-SHA guard; merge the base into main last. Preserve parent branches until their children merge. Never bypass failed required checks.
- Repository instructions, implementation and durable documentation must agree. Update this routing entry and the affected detailed rules together when boundaries or procedures change. Keep temporary task state out of permanent rules.
- Use the immutable global port registry before launches. Never renumber a registered port, modify an unrelated runtime, globally prune Docker, or delete private QA/release evidence.
- Keep implementation, local validation, persisted database effects, native/device acceptance, merge and public release as separate claims. Retired UAT stays retired unless explicitly reactivated through its governed procedure.
- For a new local QA session, request a 60-minute caretaker lease unless the task needs an explicitly justified longer lease. Stop it after acceptance rather than waiting for expiry.
- Use one shared heavy workload slot through `scripts/host_workload.py`; cap Gradle/Metro workers at two and preserve required heaps and assertions. Lightweight reads and remote waits stay outside the slot. Never nest wrappers. Preserve real live-process cleanup errors; consult the workload rule for the macOS exit race.
- Run focused checks while editing, then every required final gate. Only explicit local deterministic checks may reuse an exact-input receipt; CI, runtime, device and release gates always need their own evidence.
- Read the task-performance guide for bounded services, task profiles, compact checkpoints and cleanup: [Task performance](docs/implementations/task-performance/README.md).

## Required rule routing

Before editing, use the directory index to identify all applicable sections,
then read their complete text. The following entry points are mandatory for
their stated triggers. Domain rules also apply: search and read every relevant
section in the [complete domain index](docs/agent-rules/README.md), including later
QA-specific amendments. This index is a routing aid, not an exemption.

- **Before every task:** [Platform boundaries](docs/agent-rules/04-platform-boundaries.md); [Architecture documentation](docs/agent-rules/09-architecture-documentation.md). Apply the concise working rules above; reusable reasoning, handoff and merge steps come from the skills below.
- **Before any Git operation:** apply the task-branch, coherent-commit and dependency rules above. Use `merge-pr-stack` for graph inspection/authorized integration; the [portable minimum](docs/architecture/agent-guidance/README.md#portable-minimum) covers an unavailable skill.
- **For source, API, data or UI changes:** [Terraform rules](docs/agent-rules/07-terraform-rules.md).
- **For tests, CI, service launches or delivery:** [Permanent UAT retirement](docs/agent-rules/01-permanent-uat-retirement.md); [Shared main/UAT task mode](docs/agent-rules/03-shared-main-uat-task-mode.md); [Required validation](docs/agent-rules/11-required-validation.md); [CI scheduling](docs/agent-rules/12-ci-scheduling.md); [UAT infrastructure boundary](docs/agent-rules/13-uat-infrastructure-boundary.md); [Temporary Docker build cleanup](docs/agent-rules/14-temporary-docker-build-cleanup.md); [Host workload budget](docs/agent-rules/15-host-workload-budget.md).
- **For QA, Notion, design or acceptance:** use `pharmnote-qa-delivery` and read the applicable repository-specific rules: [Disposable QA data](docs/agent-rules/02-disposable-qa-data.md); [The `<notion-task>` Command](docs/agent-rules/05-the-notion-task-command.md).

Do not read every domain rule for an unrelated task. If a change crosses domains, read all affected contracts and their shared prerequisites. Never use this efficiency rule to omit a required gate.

## Reusable workflows

- `agent-instructions-maintenance`: maintain concise guidance, current rule routing and provenance.
- `save-project-handoff`: only the exact handoff trigger or explicit invocation.
- `merge-pr-stack`: current graph/check audit and authorized guarded integration.
- `project-runtime-control`: registered ports, shared workload ownership and scoped lifecycle/cleanup.
- `pharmnote-qa-delivery`: named QA coverage, source/design authority and exact proof/waiver scope.
- `release-artifact-verification`: local artifact identity and separately evidenced delivery stages.

A leading `<notion-task>` retains its named-batch scope; audit-only requests do not inherit write/release authority. Ordinary browser automation needs an explicit request; approved-source tasks carry only their documented proof authorization. Use the Claude Design connector for named source access.

Read the named skill when applicable. Missing skills never waive a gate; see [locations, portable procedure and source mapping](docs/architecture/agent-guidance/README.md). The existing `docs/agent-rules` remains the binding project rule set, including all newer workload, lease and provenance rules; do not duplicate it into a second contract catalog.
