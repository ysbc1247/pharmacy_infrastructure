# Repository working agreement

Read this agreement before work. It keeps immediate boundaries visible; detailed mandatory rules are routed below instead of repeating reusable procedures.

## Immediate boundaries

- Reply in English unless the user requests another language. Follow the current global agreement and the RTK shell-command requirement.
- Preserve private RDS access, fixed database/runtime-role isolation, operator/application boundaries, Terraform ownership and protected release paths. Follow the exact platform and Terraform rules before infrastructure work.
- Never expose operator/database ports or use application credentials as migration/operator authority. Keep prototype assumptions, cost governance and required validation explicit.
- UAT is permanently retired (2026-10-11). Historical UAT instructions do not authorize startup, clone refresh, routing or delivery. Keep main isolation, owned cleanup and current production controls intact.
- A leading `<notion-task>` with named QA IDs carries its scoped batch contract; audit-only requests do not. Notion owns business/persistence semantics; approved design/HTML owns visual/interaction authority. Required proof, exact waivers, integration and release stages stay separate.
- Ordinary browser automation needs an explicit request; applying/validating an approved Notion, Claude Design or governing HTML source carries only the documented read-only/local-test proof authority. Use the Claude Design connector for named source access and inspect ambiguous writes before retrying.

## Task and integration rules

- Start a new purpose-named task branch from current `main`, or the explicitly selected/follow-on base. Use the appropriate `feat/`, `fix/`, `docs/`, `data/`, `model/`, `test/` or `chore/` prefix; no personal names or `codex/` prefix.
- Preserve unrelated checkout state. Group coherent changes by reviewable layer, stage explicit paths, and never commit task work directly on `main`.
- Push the task branch and open a PR against `main`; dependent shards target their immediate parent. Merge only with current user authorization or an explicit repository-scoped exception. Required checks/reviews must pass; never force or bypass them.
- Use merge commits and a fresh full 40-character head guard before each merge. Merge dependent stacks tip-to-base through their immediate parents so only the base merge changes `main`; refresh changed parent heads/checks and retain dependency branches while children remain open.
- Keep architecture, API/data contracts, naming and validation rules synchronized with implementation docs; update `docs/README.md` for new durable documentation. Put temporary state in a handoff.
- Use proportionate observed validation. Keep changes within the request, state material assumptions, preserve existing behavior and distinguish unavailable proof from success.

## Reusable workflows

Read the named skill when its trigger applies. The skill does not broaden authority.

| Trigger | Skill |
| --- | --- |
| Changing agent guidance or extracting procedures | `agent-instructions-maintenance` |
| Exact `save` or `save:` handoff request | `save-project-handoff` |
| PR graph audit or authorized GitHub merge | `merge-pr-stack` |
| Inspecting, starting, stopping or cleaning up owned services/builders | `project-runtime-control` |
| Named QA batch, Notion/design/HTML implementation or acceptance audit | `pharmnote-qa-delivery` |
| Artifact identity or separately evidenced release-stage verification | `release-artifact-verification` |

Skill locations, portable minimums and rule provenance: [workflow routing](docs/architecture/agent-guidance/README.md).

## Mandatory scoped rules

Before changing an area, read its linked section and all other sections applicable to the same data, authorization, runtime or validation path. A skill cannot waive these contracts.

- [Permanent UAT retirement](docs/architecture/agent-guidance/repository-rules.md#section-1)
- [Disposable QA data](docs/architecture/agent-guidance/repository-rules.md#section-2)
- [Shared main/UAT task mode](docs/architecture/agent-guidance/repository-rules.md#section-3)
- [Platform boundaries](docs/architecture/agent-guidance/repository-rules.md#section-4)
- [The `<notion-task>` Command](docs/architecture/agent-guidance/repository-rules.md#section-5)
- [Terraform rules](docs/architecture/agent-guidance/repository-rules.md#section-7)
- [Prototype application assumptions](docs/architecture/agent-guidance/repository-rules.md#section-8)
- [Architecture documentation](docs/architecture/agent-guidance/repository-rules.md#section-9)
- [Cost governance](docs/architecture/agent-guidance/repository-rules.md#section-10)
- [Required validation](docs/architecture/agent-guidance/repository-rules.md#section-11)
- [CI scheduling](docs/architecture/agent-guidance/repository-rules.md#section-12)
- [UAT infrastructure boundary](docs/architecture/agent-guidance/repository-rules.md#section-13)
- [Temporary Docker build cleanup](docs/architecture/agent-guidance/repository-rules.md#section-14)

The full routed file retains the detailed contracts; do not assume a heading or this summary is sufficient evidence.
