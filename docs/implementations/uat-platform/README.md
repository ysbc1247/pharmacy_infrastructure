# UAT operator and delivery contract

UAT reuses the existing RDS host on port 5432 with database `pharmnote_uat`. A PostgreSQL instance has one listener port; database names and restricted roles provide isolation on that listener. No second RDS, public database endpoint or extra database listener is created. The web URL is `https://uat.pharm-note.com` and the API URL is `https://uat-api.pharm-note.com`. They are configured targets until live deployment evidence is recorded.

## Ownership and bootstrap

`uat.tf`, `uat_domains.tf`, `uat_deployment_iam.tf`, `uat_operator.tf` and `uat_main_migration.tf` are optional additions to the existing prototype root. Set `uat_enabled=true` with a unique `uat_clone_id`, retain any previous access-point IDs explicitly, and initially leave `main_runtime_enforced=false`. Review the exact saved plan through the trusted-main workflow. Existing web certificate SAN expansion is an expected create-before-destroy replacement; an RDS, main networking or unrelated replacement is not.

Run `prepare-main-role` through `uat-operations.yml` to provision Standard SSM runtime credentials. Deploy the backend containing the separate `MainDatabaseMigration` entry point before applying main runtime enforcement. Main delivery then runs a dedicated ten-minute migration task with the owner credential, while the application has only its runtime credentials and Liquibase disabled. The operator is a fifteen-minute one-off task, never a standing service. Both acquire advisory lock `736182946210` in the `postgres` database. `prototype-apply` operations also share workflow concurrency with Terraform.

Operator image authentication uses a mode-0600 Docker auth file in a private job directory, removed in an always-run cleanup. ECR credentials and their encoded form are masked; no login helper or persistent macOS Keychain state is required. A pinned Buildx setup inside that isolated configuration builds and loads the explicit linux/amd64 image before the local vulnerability scan, avoiding the ARM64 runner legacy-builder platform mismatch.

The operator image declares `/tmp` as a volume owned by UID/GID 10002 with mode 0700. ECS initializes the matching ephemeral mount from that declaration; an undeclared mount defaults to root ownership and prevents the restricted process from creating a private dump directory. The local rehearsal uses the declared volume with a read-only root, without overriding permissions through tmpfs. This follows [AWS bind-mount ownership guidance](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/bind-mounts.html). The first live clone attempt stopped before capture with this mount-permission error; main remained healthy and no generation manifest was published.

The UAT backend workflow publishes a tested/scanned immutable image and has no ECS write permission. The infrastructure operator checks that exact digest's scan, the actual stable main runtime, the active generation, restricted database access, independent keys and fresh shared-RDS capacity before starting UAT. At least three fresh minute samples must show CPU below 70%, free memory at least 100 MiB, free storage at least the greater of 5 GiB and three source-database sizes, and 20 connections of reserve. Failure requires investigation; capacity is never automatically purchased.

The UAT connection pool is limited to two connections with zero minimum idle and a five-second acquisition timeout. Each connection sets a 15-second statement timeout, two-second lock timeout and 30-second idle-in-transaction timeout. Clone also requires the actually deployed restricted main runtime before pausing it.

## Clone, verify and promote

Use an explicit new generation and the protected `UAT_ALLOWED_USER_IDS` variable resolved from approved existing accounts. The caller first verifies an independent ten-minute schedule that restores only main desired count. The operator stops main briefly, waits for all its tasks to stop, requires no other database clients, and holds native SHARE locks across all source tables. A single exported repeatable-read snapshot feeds the dump, schema digest, every table's row count/hash and 1,000-row chunk hashes. Duplicate rows, canonical types, extensions and schema inventory are included. Invalid indexes, foreign servers, subscriptions, large objects, future-dated authentication rows and user sequences fail closed; these need an explicit adapter if introduced later.

ECS running counts may become zero before the terminating task receives its shutdown signal. The operator therefore holds the write fence and allows at most 60 seconds for every other source client to disconnect before exporting the snapshot. It neither excludes nor terminates any remaining client. The live rehearsal exposed this ordering: the source-client guard rejected capture at 13:42:07 UTC, and the old main pool closed at 13:42:22 UTC. The bounded drain handles this shutdown lag while preserving the zero-other-clients requirement and independent recovery deadline.

Private signature files are decrypted, checked against their content-addressed names and database references, re-encrypted with the new generation key, and read back for verification. Main resumes before candidate restore and comparison. Source rows are not rewritten. Ownership/ACLs, authentication cutoff and encryption material intentionally differ; schema definitions and row values must match the captured source snapshot. Imported session and invitation rows remain intact but cannot authenticate in UAT.

Restore occurs only into `pharmnote_uat_build_<generation-hash>`, never main or active UAT. Only aggregate hashes/counts and file hashes go to the existing encrypted state bucket; raw dumps remain in private ephemeral task storage. A database comment, S3 manifest hash and Standard SSM generation journal bind the verified candidate. Promotion rechecks all data/schema/files and database OID, stops UAT, journals intent and atomically renames the candidate to `pharmnote_uat`, retaining the previous database. Repeated promotion resumes safely by matching both generation and OID. Promotion leaves UAT stopped.

## Bounded use and recovery

Dispatch the following only from current trusted main. These examples select operations; substitute an already applied generation and a verified backend digest rather than inventing either value.

```bash
gh workflow run uat-operations.yml --ref main -f operation=prepare-main-role -f clone_id="$CLONE_ID"
gh workflow run uat-operations.yml --ref main -f operation=clone -f clone_id="$CLONE_ID"
gh workflow run uat-operations.yml --ref main -f operation=promote -f clone_id="$CLONE_ID"
gh workflow run uat-operations.yml --ref main -f operation=start -f clone_id="$CLONE_ID" -f image_digest="$BACKEND_DIGEST" -f minutes=60
gh workflow run uat-operations.yml --ref main -f operation=stop -f clone_id="$CLONE_ID"
```

Start accepts 2–240 minutes. A one-time UAT-only stop schedule is created and read back before desired count becomes one. Only after that may a recorded previous stop be removed. Readiness must match the exact new task definition; a failed rollout stops UAT again and retains its independent stop deadline. A workflow interruption cannot cancel the scheduler. Stop is repeatable; after automatic expiry run stop to reconcile the control journal before maintenance. The caller restores and verifies main before deleting a clone recovery schedule; failed recovery retains the schedule. Do not infer healthy recovery solely from a requested ECS count.

Rollback operates on a known retained database/OID and returns it to `pharmnote_uat`, quarantining the newer database. It is repeatable and leaves compute stopped. Then apply the previous clone ID/access point and retained list, select that generation's matching backend image, and start normally. Never start an old database with a new file key or mount. Retain previous database, access point, keys, image and manifest for at least 48 hours after acceptance. Cleanup is deliberately manual and separately reviewed; there is no automatic drop/delete command. New clone attempts after partial capture use a new generation and empty file directory.

## Verification status

Implementation is not a live deployment result. Local default Terraform mock tests and a synthetic PostgreSQL 18.3 dump/restore, file re-encryption, permission, repeat-promotion and rollback rehearsal passed during development. The dependent isolation-test milestone provides repeatable committed coverage. Live AWS apply, real snapshot parity, TLS, web login/mutations, native TestFlight delivery and main unchanged checks remain required before a completed-delivery claim.

The committed isolation suite passed on 2026-09-22: six prototype Terraform mock plan tests, two bootstrap mock tests, thirteen operator failure-path tests and one complete PostgreSQL 18.3 clone/promotion/rollback integration scenario. The scenario includes 9 tables, 1,007 rows with duplicates and mixed PostgreSQL types, RLS, four extensions, encrypted signature verification, tamper rejection, capture failure recovery and lock contention. Its owner has CREATEDB/CREATEROLE without superuser/BYPASSRLS. Terraform formatting/validation, TFLint, actionlint, shellcheck, tunnel regression checks, default and UAT-enabled high/critical configuration scans, and the operator image high/critical vulnerability scan passed. The read-only tunnel prerequisite check succeeded under the intended AWS profile; no tunnel was left running. These are local/mock and read-only results, not AWS provisioning evidence.

Run the failure suite in a virtual environment containing `scripts/uat/requirements.lock` with `python -m unittest discover -s scripts/uat/tests -p 'test_*.py' -v`. Run `scripts/uat/tests/run-integration.sh` for the isolated Docker rehearsal; it publishes no host ports and removes its temporary PostgreSQL container on exit. Both run in infrastructure CI, and the operation workflow reruns failure tests before launching a maintenance task.
