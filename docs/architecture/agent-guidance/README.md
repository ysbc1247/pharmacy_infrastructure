# Agent workflow routing

This change removes repeated task procedures from automatically loaded guidance.
Repository-specific requirements remain in the root/nested agreement or its
explicitly routed rule sections. Current direct user instructions take precedence.
An installed skill supplies procedure; it never supplies new authority or a new
product requirement. Read the applicable linked repository rules before editing.

## Skill access

Use the named installed skill from the session catalog. On this workstation its
entrypoint is `/Users/theokim/.codex/skills/<name>/SKILL.md`. Read the entrypoint and
only its relevant references. Do not copy it into `AGENTS.md`. If a skill is absent,
report that limitation and follow the portable minimum below plus the current
repository runbooks; missing tooling never waives evidence or authorization gates.

## Portable minimum

- Preserve the current GitHub identity unless the user selects another account.
  For an explicitly selected account, switch and verify its login before each
  authenticated GitHub/remote operation; use repository-local author configuration.
- Work on a new purpose-named branch from current main or the selected/follow-on
  base, with coherent layer-scoped commits and explicit staged paths. Preserve
  unrelated changes. Push a PR to main, or to the immediate parent for a shard.
- Merge only under current authorization. Inspect the whole relevant PR graph,
  required checks and reviews before the first mutation. For a stack, merge the
  tip into its immediate parent, refresh that parent's head/checks, then continue
  toward main. Never flatten/retarget the stack to main or bypass a blocked gate.
- Immediately before each merge, refresh its full head SHA and use
  `gh pr merge <pr> --merge --match-head-commit <fresh-40-character-sha>`.
  Keep merge history and dependency branches; verify actual GitHub/main results.
  Resolve only mechanical conflicts. Merge authorization does not grant deployment
  or production-monitoring authority.
- The handoff trigger is exactly `save` (case-insensitive), or a message starting
  with `save:`; a discussion of the word is not a trigger. Inspect live Git diffs,
  validation and owned services. Update affected implementation READMEs, write
  `docs/next-steps/README.md`, and preserve an identical timestamped archive under
  `docs/next-steps/history/`. Include timezone, branch/full HEAD, completed paths,
  actual checks, services/ports/database and credential source (never secrets),
  staged/unstaged/untracked state, decisions, risks, exact next/resume/validate/stop
  steps and a ready-to-paste continuation prompt. Update documentation indexes.
  Saving alone never authorizes commit, push, merge, deployment or deletion.
- Before launching services, resolve canonical ownership, read the complete
  immutable port registry and current TCP/UDP listeners, and use the canonical
  managed launcher. Never choose fallback ports, reuse another project's port,
  drop protected data, kill an unverified process or globally prune Docker.
  Register task-owned builder cleanup before creation and verify it afterward.
- Preserve architecture/contract/validation rules and keep durable docs/indexes
  consistent. Use fresh, proportionate validation; never claim an unobserved test,
  acceptance, deployment, signature or public release. Do not retain secrets.

## Refactor provenance

`rule-map.json` records original content hashes, source line ranges, every bullet
rule and its disposition/destination. Unchanged specialized rules are kept in
`repository-rules*.md` when present; their paths are repository-root relative
unless a Markdown link explicitly resolves otherwise. Generic workflow rules
are superseded only by the current direct user agreement and the routed skills.
Temporary historical task snapshots are removed from the working agreement;
their exact source remains in Git at the recorded base SHA.

The existing global agreement remains applicable. Do not infer that this cleanup
measures actual host instruction loading. Official discovery reference:
https://learn.chatgpt.com/docs/agent-configuration/agents-md

## Existing binding project rules

The existing [agent-rule index](../../agent-rules/README.md) remains canonical for specialized requirements, including the newly merged workload, lease and provenance controls. Shared skill routing removes repeated mandatory boilerplate reads; it neither deletes these documents nor substitutes a second product-rule copy. Their unchanged Git blob identities are recorded in `rule-map.json`.
