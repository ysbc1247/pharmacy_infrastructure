## Temporary Docker build cleanup

- Keep `docker/setup-buildx-action` cleanup enabled. Remove only the job-scoped registry auth file in an `always()` step; preserve `DOCKER_CONFIG` builder metadata until the action post cleanup removes its temporary builder. Verify task-owned containers are gone after success, failure or cancellation; reconcile interrupted leftovers only after excluding active builds, and never use global Docker prune.

- Serialize disposable fixture prepare/track/cleanup commands with trusted UAT start/stop/migration operations; they share the PostgreSQL maintenance lock. Wait for the exact workflow outcome before another fixture DB command. Reconcile acknowledged lock refusals and clone capacity refusals without reseeding or widening guards; preserve the same journal until cleanup, observed credential rejection after conservative access expiry, and watcher exit are verified.

- UAT may enable the fixed `demo`/`admin` prototype shortcut only with a compatible backend that checks the configured administrator UUID against the explicit generation tester allowlist. Never auto-allowlist a user or expose a password in client artifacts; preserve origin checks, audit, lockout, rate limits and the verified stop schedule.

