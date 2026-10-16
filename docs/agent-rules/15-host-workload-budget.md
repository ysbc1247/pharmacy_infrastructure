## Host workload budget

- Run heavy local compilation, full tests, bundles, container builds and native builds through `python3 scripts/host_workload.py run --label <purpose> -- <command>`. All PharmNote repositories share one per-user host lock; do not nest wrappers or bypass a busy slot. Keep independent inspection and remote waits outside it.
- Keep each managed runtime bounded and task-owned; use `--resource runtime --timeout-seconds 3600 --stop-file <owned-path>` for generic child processes, or the existing database-aware QA caretaker. Never stop unrelated services or change registered ports for performance.
- Preserve all required validation and release gates. Local validation receipts may be reused only with identical source, command, environment and explicit dependency/toolchain digest; CI always reruns. See `docs/implementations/task-performance/README.md`.

On macOS, a process-group permission error after exit is benign only after a fresh process-table read proves there are no live members. A live-group denial remains a cleanup failure and must not be suppressed.
