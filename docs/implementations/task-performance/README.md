# Task performance

The dedicated runners and interactive tasks share the same Mac. Independent repository concurrency groups cannot enforce its capacity, so the version-1 `scripts/host_workload.py` protocol uses a common per-user advisory lock at `~/Library/Caches/PharmNote/workloads/heavy.lock`. The four repositories carry identical standalone copies to avoid a runtime checkout/network dependency. Change and validate all copies together.

Heavy leaf commands acquire the slot with a 20-minute deadline; lightweight inspection and external waits remain concurrent. Queue time is separate from execution time. The wrapper preserves exit codes, records private hash-only command metadata and child resource usage, handles cancellation/timeout, and terminates only its child process group. It never unlinks the shared lock inode. A force-killed wrapper can leave a child holding the inherited lock; inspect ownership rather than deleting the lock or killing unrelated processes.

Use the same wrapper locally and in CI. Workflow time budgets include bounded queue time; execution deadlines and every assertion, scan, probe and release barrier remain enforced. CI retains main-only triggers. Existing npm/Gradle/Trivy/OCI download caches are preserved.

`validation_receipt.py` is opt-in for local deterministic validation only. It hashes tracked and nonignored untracked file contents, command, environment and an explicit external toolchain/dependency digest. Changed inputs, missing/deleted source, failures, age and CI invalidate reuse. It cannot replace source freshness, runtime/database effects, device acceptance, required PR checks or release evidence.

`host_health.py --seconds 20` samples host CPU, resident memory and swap counters without recording command arguments or environment values. Compare equivalent workloads; do not treat retained swap, worktree count or deleted images as measured RAM savings.

## Task flow

1. Identify the repository, task branch, affected contracts and a measurable completion condition. Read the compact working agreement and only the applicable complete rule sections. Preserve the existing stack and unrelated work.
2. Use low reasoning for lookups, small edits and status checks; medium for routine implementation; high for difficult debugging, architecture or release decisions. Explicit user selection wins. The installed `pharmnote-quick`, `pharmnote-standard` and `pharmnote-deep` CLI profiles retain the existing model and change only effort. Desktop chats can retain their own effort override; select the matching level in the chat. A guide does not silently change a running chat.
3. Run focused deterministic tests during edits. Run the complete required repository gates at the review milestone. Capture source SHA, command identity, environment/dependency identity, result and timestamp. Do not repeat an unchanged local full gate merely because the conversation advanced.
4. Put each heavy leaf command behind the shared host wrapper. Do not hold the slot during cloud-build polling, deployment waits, research or approval waits. Gradle has two workers with existing heaps; Metro has two workers; existing Jest/Vitest limits remain. Keep required assertions, security scans and device checks intact.
5. Finish one coherent QA/domain milestone, record a compact checkpoint, and continue from that checkpoint. A fresh chat requires the user's request; don't create chats automatically. Before context grows excessively, keep the checkpoint updated so a user-requested handoff needs no reconstruction. The explicit `save` command retains its complete canonical/history documentation contract.
6. Stop task-owned local services with the existing caretaker, verify owned database cleanup and process exit, remove temporary builders, and retain private evidence. On the shared Mac, only stop Docker Desktop after checking that no containers, builds, other tasks or runners need it. Keep Resource Saver enabled when Docker is otherwise idle.

## Local commands

From this repository, use `rtk proxy python3 scripts/host_workload.py run --label short-purpose --timeout-seconds 1800 -- <heavy command>`. Labels must not contain secrets. `status` reports whether the heavy slot is occupied. Inspect the private receipt when a queue wait or command times out; never delete the lock file to bypass another owner.

For backend checks, resolve Docker Desktop's active endpoint before Testcontainers and use Java 25. The CI workflow resolves the endpoint explicitly; do the equivalent locally. Do not assume `/var/run/docker.sock` exists on the host. Preserve `TESTCONTAINERS_DOCKER_SOCKET_OVERRIDE=/var/run/docker.sock` for the container-side cleanup helper. Check `docker info` before starting a full test run.

For deterministic local validation, `validation_receipt.py --label short-purpose --environment-digest <sha256> --reuse -- <command>` runs through the heavy slot or reuses a matching recent success. The supplied SHA-256 must cover the actual installed dependency tree/toolchain and any ignored inputs consumed by the command. A lockfile alone does not prove installed dependencies are unchanged. If those inputs cannot be identified reliably, omit `--reuse` and run fresh validation. Never use this cache for databases, browser/device evidence, remote sources, release acceptance or required CI checks.

Long-running QA services use the repository's ownership-aware caretaker and its lease/stop operation. Request `--ttl-minutes 60` for a normal QA session; extend only when the task needs it. Existing explicit lease limits remain supported. For a simple foreground service without database cleanup needs, the generic wrapper supports `--resource runtime --timeout-seconds 3600 --stop-file <fresh-private-task-path>`. This does not hold the heavy slot. A stop request, cancellation or timeout terminates only that wrapper's child process group. Do not place a database-owning caretaker behind a short grace deadline; use its native shutdown so ownership checks and database disposal complete.

## Checkpoint fields

Keep each checkpoint short: objective and current milestone; repositories and full source SHAs; exact PR parent chain; passed and failed gates with evidence paths; changed inputs since the last gate; owned processes, ports, database identity and stop command; blockers and the next concrete command. Link private evidence rather than copying logs or credentials. Checkpoints supplement the explicit `save` handoff; they do not weaken its required fields.

## Filesystem and worktree lifecycle

Search scoped source directories first. Generated dependency, compiler and bundle output is excluded from editor searches/watchers through `.vscode/settings.json`; these settings affect compatible editors, not macOS-wide indexing or Metro module resolution. Do not ignore `node_modules` in Metro's dependency watcher or disable system indexing globally.

Archive completed worktrees only after checking their latest status, open PR head/base dependencies, active process ownership and source recoverability. Preserve dirty/unmerged trees, locked worktrees, unknown ignored files, credentials, release artifacts and evidence. Keep a manifest with path, branch, HEAD and source archive outside the watched workspace. Remove a clean worktree through Git; never use a global prune or delete branch dependencies. Git metadata pruning is limited to confirmed nonexistent worktree directories and keeps branch refs.

Keep one worktree per active coherent job, reuse its checkout across that job's stack, and archive it at completion. Additional worktrees are justified by isolation, not by every conversational turn. Avoid running duplicate development servers against the same project ports.

## Measurement and tradeoffs

The queue limits peak competing local work; it can increase an individual job's queue time. Measure queue and execution separately, plus host swap deltas and peak memory. Resident-memory samples, disk cleanup and retained swap are different quantities. No fixed speedup is promised. Filesystem-service CPU needs observation after equivalent workloads; do not restart `fseventsd` blindly or attribute all its activity to Codex.

The entry-point instruction files are kept below 32 KiB so normal instruction discovery can include them. Domain sections remain binding and may be longer. Initial migration hashes verify preservation; they are historical provenance, not a ban on future rule changes.

Profile configuration follows [official Codex advanced configuration](https://learn.chatgpt.com/docs/config-file/config-advanced): named CLI profiles are separate `~/.codex/<name>.config.toml` files, not legacy `[profiles]` tables. Templates live in the infrastructure repository's task-performance directory.

Darwin may return EPERM for a process group that has just exited. The wrapper checks current group membership before treating that race as complete; a live group still produces an error. Regression tests cover both outcomes.
