# Task performance

The dedicated runners and interactive tasks share the same Mac. Independent repository concurrency groups cannot enforce its capacity, so the version-1 `scripts/host_workload.py` protocol uses a common per-user advisory lock at `~/Library/Caches/PharmNote/workloads/heavy.lock`. The four repositories carry identical standalone copies to avoid a runtime checkout/network dependency. Change and validate all copies together.

Heavy leaf commands acquire the slot with a 20-minute deadline; lightweight inspection and external waits remain concurrent. Queue time is separate from execution time. The wrapper preserves exit codes, records private hash-only command metadata and child resource usage, handles cancellation/timeout, and terminates only its child process group. It never unlinks the shared lock inode. A force-killed wrapper can leave a child holding the inherited lock; inspect ownership rather than deleting the lock or killing unrelated processes.

Use the same wrapper locally and in CI. Workflow time budgets include bounded queue time; execution deadlines and every assertion, scan, probe and release barrier remain enforced. CI retains main-only triggers. Existing npm/Gradle/Trivy/OCI download caches are preserved.

`validation_receipt.py` is opt-in for local deterministic validation only. It hashes tracked and nonignored untracked file contents, command, environment and an explicit external toolchain/dependency digest. Changed inputs, missing/deleted source, failures, age and CI invalidate reuse. It cannot replace source freshness, runtime/database effects, device acceptance, required PR checks or release evidence.

`host_health.py --seconds 20` samples host CPU, resident memory and swap counters without recording command arguments or environment values. Compare equivalent workloads; do not treat retained swap, worktree count or deleted images as measured RAM savings.
