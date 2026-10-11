# UAT operator and delivery contract

**Superseded on 2026-10-11:** the owner permanently retired UAT. Current implementation and deployment evidence are in [UAT retirement](../../implementations/uat-retirement/README.md). Main alone retains 0.5 vCPU / 2 GiB; the earlier shared-mode sections below are historical and must not authorize a restart.

Current shared-task option (updated 2026-10-11): the owner accepted cohosting main and UAT without a second billed task, then approved 512 CPU/2048 MiB after UAT exceeded its former 400 MiB limit. The memory increase adds about USD 3.73 per 730-hour month; CPU and task/IP count stay unchanged. When enabled, the [shared-task contract](../../implementations/uat-shared-task/README.md) supersedes the separate-task, bounded-session and independent task-IAM rules in the historical design below. Database credentials, JWT admission and separate mounts remain required; task IAM/network/restarts are shared. Legacy lifecycle operations are blocked in this mode.

The 2026-10-10 UAT administrator shortcut change enables `AUTH_PROTOTYPE_ADMIN_SHORTCUT_ENABLED` for fixed tenant `demo` and login `admin`. The deployed API must enforce `UAT_ALLOWED_USER_IDS` for this path. Include the verified existing administrator UUID in the current generation parameter through an explicit operator update; preserve all existing testers and never infer membership from a role alone. This supersedes the historical shortcut-disabled proof below. Database/file/key isolation, two-connection pool, desired count zero and verified bounded stop schedule remain required. Roll out the compatible API image before starting with this template; no main capacity, domain, role or cost changes are required.

UAT reuses the existing RDS host on port 5432 with database `pharmnote_uat`. A PostgreSQL instance has one listener port; database names and restricted roles provide isolation on that listener. No second RDS, public database endpoint or extra database listener is created. The web URL is `https://uat.pharm-note.com` and the API URL is `https://uat-api.pharm-note.com`. Both HTTPS routes are deployed; the API is available during bounded UAT sessions. See the dated live acceptance record below.

## Ownership and bootstrap

`uat.tf`, `uat_domains.tf`, `uat_deployment_iam.tf`, `uat_operator.tf` and `uat_main_migration.tf` are optional additions to the existing prototype root. Set `uat_enabled=true` with a unique `uat_clone_id`, retain any previous access-point IDs explicitly, and initially leave `main_runtime_enforced=false`. Review the exact saved plan through the trusted-main workflow. Existing web certificate SAN expansion is an expected create-before-destroy replacement; an RDS, main networking or unrelated replacement is not.

Run `prepare-main-role` through `uat-operations.yml` to provision Standard SSM runtime credentials. Deploy the backend containing the separate `MainDatabaseMigration` entry point before applying main runtime enforcement. Main delivery then runs a dedicated ten-minute migration task with the owner credential, while the application has only its runtime credentials and Liquibase disabled. The operator is a fifteen-minute one-off task, never a standing service. Both acquire advisory lock `736182946210` in the `postgres` database. `prototype-apply` operations also share workflow concurrency with Terraform.

Operator image authentication uses a mode-0600 Docker auth file in a private job directory. An always-run cleanup removes only `config.json`; it preserves builder metadata until the explicitly enabled Buildx post cleanup removes the temporary builder. Verify the task-owned container is gone after every outcome, and reconcile interrupted inactive leftovers by exact builder identity rather than global prune. ECR credentials and their encoded form are masked; no login helper or persistent macOS Keychain state is required. A pinned Buildx setup inside that isolated configuration builds and loads the explicit linux/amd64 image before the local vulnerability scan, avoiding the ARM64 runner legacy-builder platform mismatch.

The operator image declares `/tmp` as a volume owned by UID/GID 10002 with mode 0700. ECS initializes the matching ephemeral mount from that declaration; an undeclared mount defaults to root ownership and prevents the restricted process from creating a private dump directory. The local rehearsal uses the declared volume with a read-only root, without overriding permissions through tmpfs. This follows [AWS bind-mount ownership guidance](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/bind-mounts.html). The first live clone attempt stopped before capture with this mount-permission error; main remained healthy and no generation manifest was published.

The UAT backend workflow publishes a tested/scanned immutable image and has no ECS write permission. Before starting UAT, the infrastructure operator verifies that exact digest's scan, the actual stable main runtime, the active generation, restricted database access, independent keys and a durable stop schedule. Normal startup does not read capacity metrics or require CPU, memory, storage or connection-reserve thresholds. Public readiness must pass for the exact new task definition; a failed rollout stops UAT again.

Capacity thresholds apply only to database cloning, which copies the source database and files. Clone preflight requires at least three fresh minute samples, CPU below 70%, free memory at least 100 MiB, free storage at least the greater of 5 GiB and three source-database sizes, and 20 connections of reserve. A clone refusal requires investigation; capacity is never automatically purchased.

The UAT connection pool is limited to two connections with zero minimum idle and a five-second acquisition timeout. Each connection sets a 15-second statement timeout, two-second lock timeout and 30-second idle-in-transaction timeout. Clone also requires the actually deployed restricted main runtime before pausing it.

## Clone, verify and promote

Use an explicit new generation and the protected `UAT_ALLOWED_USER_IDS` variable resolved from approved existing accounts. The caller first verifies an independent ten-minute schedule that restores only main desired count. The operator stops main briefly, waits for all its tasks to stop, requires no other database clients, and holds native SHARE locks across all source tables. A single exported repeatable-read snapshot feeds the dump, schema digest, every table's row count/hash and 1,000-row chunk hashes. Duplicate rows, canonical types, extensions and schema inventory are included. Invalid indexes, foreign servers, subscriptions, large objects, future-dated authentication rows and user sequences fail closed; these need an explicit adapter if introduced later.

ECS running counts may become zero before the terminating task receives its shutdown signal. The operator therefore holds the write fence and allows at most 60 seconds for every other source client to disconnect before exporting the snapshot. It neither excludes nor terminates any remaining client. The live rehearsal exposed this ordering: the source-client guard rejected capture at 13:42:07 UTC, and the old main pool closed at 13:42:22 UTC. The bounded drain handles this shutdown lag while preserving the zero-other-clients requirement and independent recovery deadline.

Private signature files are decrypted, checked against their content-addressed names and database references, re-encrypted with the new generation key, and read back for verification. Main resumes before candidate restore and comparison. Source rows are not rewritten. Ownership/ACLs, authentication cutoff and encryption material intentionally differ; schema definitions and row values must match the captured source snapshot. Imported session and invitation rows remain intact but cannot authenticate in UAT.

PostgreSQL can reparse a lossless varchar-array-to-text-array cast into equivalent per-element casts during dump/restore, as explained in the [PostgreSQL maintainers' discussion](https://www.postgresql.org/message-id/CAKFQuwZ%2B9J6M4E-uQy5nCgn_mgFjc%3DoO2ypnh1A7N-oc%2BisvJA%40mail.gmail.com). Schema hashing canonicalizes only that literal, unbounded-varchar case, retaining every value and its order. All other SQL differences, bounded casts, quoted content and function bodies remain significant. The first captured live candidate passed complete row comparison but was quarantined when this representation difference appeared in check constraints and one partial index; it was never promoted. A retry uses a fresh generation and retains the unpublished candidate for inspection.

Restore occurs only into `pharmnote_uat_build_<generation-hash>`, never main or active UAT. Only aggregate hashes/counts and file hashes go to the existing encrypted state bucket; raw dumps remain in private ephemeral task storage. A database comment, S3 manifest hash and Standard SSM generation journal bind the verified candidate. Promotion rechecks all data/schema/files and database OID, stops UAT, journals intent and atomically renames the candidate to `pharmnote_uat`, retaining the previous database. Repeated promotion resumes safely by matching both generation and OID. Promotion leaves UAT stopped.

## Disposable QA coordination

The backend fixture operator uses the same maintenance lock as this operator.
Serialize fixture prepare/track/cleanup and UAT lifecycle/migration commands;
wait for the exact acknowledged workflow outcome before issuing another
fixture DB command. Starting UAT while committed-root tracking is in progress
can correctly refuse the lock. Preserve the same ownership journal and
recorded request rather than reseeding or bypassing the lock.

After an acknowledged refusal, verify stopped service/control and inspect
only the exact task's sanitized reason. Retry a lock refusal after the
conflicting operation ends. Clone capacity refusals require fresh metrics
that satisfy the clone guards; ordinary startup has no capacity threshold.
A refusal never authorizes resizing, clone refresh, tester admission
widening or a second unobserved start. Committed cleanup remains authoritative;
subsequent credential tests wait for conservative access expiry and keep
private recovery inputs until observed rejection and final removal.

## Bounded use and recovery

### Startup policy correction — 2026-10-09

The owner requested threshold-free UAT startup after the existing 100 MiB memory cutoff prevented login while production remained healthy. The previous implementation reused the clone preflight for ordinary startup and rejected any low sample in the preceding six minutes. That cutoff was an initial heuristic, not memory reserved for main or a measured minimum needed for login.

`lifecycle.start` now omits the clone capacity preflight entirely. Lowering the cutoff or introducing an override would retain an arbitrary admission threshold, so neither is used. The shared database still has no per-environment memory reservation; startup verifies the existing isolation, image, main service state, stop deadline and UAT readiness contracts. The two-connection UAT pool and query timeouts remain bounded. Clone/restore behavior, instance size and on-demand session duration are unchanged. Runtime availability and successful login must be verified separately after the change reaches trusted main.

Local validation on 2026-10-09 passed all 15 operator tests, including successful startup when capacity metrics would refuse or be unavailable; the real PostgreSQL clone/promotion/rollback rehearsal; 2 bootstrap and 21 prototype Terraform tests; Terraform formatting/validation, TFLint, actionlint, shell syntax/ShellCheck and tunnel regression checks. Configuration scans and the rebuilt amd64 operator image scan reported zero HIGH/CRITICAL findings. The live read-only RDS tunnel prerequisite check passed. The synthetic rehearsal container was removed, leaving the pre-existing local database intact. An initial Python 3.9 dependency install was corrected to the workflow's Homebrew Python; prototype validation used an isolated Terraform data directory after the existing local backend cache attempted an unauthorized state read. No infrastructure apply or live startup is implied by these local results.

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

The local and synthetic results below are retained as development evidence. The live acceptance record separately identifies applied resources, the captured baseline, deployed runtime checks and client delivery.

The committed isolation suite passed on 2026-09-22: six prototype Terraform mock plan tests, two bootstrap mock tests, thirteen operator failure-path tests and one complete PostgreSQL 18.3 clone/promotion/rollback integration scenario. The scenario includes 9 tables, 1,007 rows with duplicates and mixed PostgreSQL types, RLS, four extensions, encrypted signature verification, tamper rejection, capture failure recovery and lock contention. Its owner has CREATEDB/CREATEROLE without superuser/BYPASSRLS. Terraform formatting/validation, TFLint, actionlint, shellcheck, tunnel regression checks, default and UAT-enabled high/critical configuration scans, and the operator image high/critical vulnerability scan passed. The read-only tunnel prerequisite check succeeded under the intended AWS profile; no tunnel was left running. These are local/mock and read-only results, not AWS provisioning evidence.

Run the failure suite in a virtual environment containing `scripts/uat/requirements.lock` with `python -m unittest discover -s scripts/uat/tests -p 'test_*.py' -v`. Run `scripts/uat/tests/run-integration.sh` for the isolated Docker rehearsal; it publishes no host ports and removes its temporary PostgreSQL container on exit. Both run in infrastructure CI, and the operation workflow reruns failure tests before launching a maintenance task.

## UAT pool startup correction

Live start run `35738039194` failed and safely returned UAT desired count to zero. Spring Boot interpreted the extra underscores in `SPRING_DATASOURCE_HIKARI_CONNECTION_INIT_SQL` as nested property traversal, opened the pool during binding, then rejected configuration of the sealed pool. The exact live names reproduced that failure in the backend restricted-role PostgreSQL integration context.

The task now uses Spring Boot's documented environment naming: dots become underscores and dashes are removed (`MAXIMUMPOOLSIZE`, `MINIMUMIDLE`, `CONNECTIONTIMEOUT`, `CONNECTIONINITSQL`). Pool limits remain two connections, zero idle, five-second acquisition, and session timeouts of 15/2/30 seconds. See [Spring Boot environment binding](https://docs.spring.io/spring-boot/reference/features/external-config.html#features.external-config.typesafe-configuration-properties.relaxed-binding.environment-variables). Terraform assertions cover all four values; backend acceptance checks the actual pool and SQL `SHOW` values. This correction does not alter the promoted clone or main task configuration. The reviewed pool correction was applied in run `35739761823`; restart `35739914412` passed with task definition revision 5.

## Live acceptance — 2026-09-22

The existing Seoul RDS remains one private `db.t4g.micro`, PostgreSQL 18.3, port 5432, with 20 GiB allocated storage. No RDS instance, standing compute capacity, NAT gateway, load balancer, hosted zone, customer-managed KMS key or Secrets Manager secret was added for UAT. The separate stopped-by-default ECS service uses the existing network, EFS, VPC Link and Amplify application. Testing and retained data/images incur metered usage.

Generation **`uat-20260922-baseline-02`** was cloned in [run 35737278452](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/35737278452) and promoted in [run 35737855268](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/35737855268). Its exported main snapshot cutoff is **2026-09-22 14:01:58 UTC / 23:01:58 KST**. Complete logical comparison verified **54 tables, 12,755 rows, three schemas, four extensions and 18 encrypted signature files**. The comparison included every row/chunk and schema definition; it was not a sample. See [aggregate clone evidence](evidence/clone.json). The manifest is encrypted in the existing state bucket under `prototype/uat/uat-20260922-baseline-02/baseline-manifest.json`; raw dumps and customer rows are not committed.

The clone is a point-in-time baseline, not ongoing replication. Subsequent test sign-ins and UAT business changes intentionally diverge from main. Normal main acceptance login/refresh/logout changes authentication and audit records; no claim is made that every main row stayed unchanged throughout this task. Restore and promotion never targeted main. The unpublished generation-01 candidate and its encrypted EFS directory remain quarantined and unmounted; do not promote it or delete it as routine cleanup.

[Start 35739914412](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/35739914412) passed with `pharmnote-prototype-uat-backend:5`, backend digest `sha256:b902aaf33d35d3aa3f2faf9107d685eb2bf672a1ba5b7699f3aefe9eaab07f33`. The initial accepted session has an independently verified stop at **2026-09-23 00:54:19 KST** (15:54:19 UTC Sep 22). This is a recorded session deadline, not a perpetual operating schedule. Use the current control journal for later sessions.

Live [database isolation](evidence/database-isolation.json) verified both restricted roles, TLS, no ownership/administrative inheritance, denied cross-database CONNECT and login, zero unscoped RLS products, independent signing/encryption keys and three allowed users. [API proof](evidence/api-isolation.json) verified ordinary main/UAT login and catalog reads, rejected cross-environment access tokens, rejected a refresh token actually copied in the baseline, and successful fresh UAT rotation. Both acceptance API sessions were logged out. [HTTP boundaries](evidence/http-isolation.json) admit only the UAT origin, reject main/unrelated origins, disable passwordless admin login and reject public inquiry writes. [Runtime signature proof](evidence/signature-runtime.json) read all eight copied signatures authorized to the approved sales tester through the live API and matched every plaintext digest, without retaining response content.

[Resource inventory](evidence/shared-resources.json) records the unchanged RDS and additional logical storage. Main remains independently deployed under its restricted role; migration credentials run only in the bounded owner job. UAT startup failures were observed and corrected without relaxing guards: operator temporary-volume ownership, graceful source-client drain, PostgreSQL's equivalent array-cast rendering, and Hikari environment binding. The failed application start was stopped and its control journal reconciled before the accepted restart.

Web source `2d3c7c3cce0651e0c247f029e24497bc90c8479e` was delivered by [35740479933](https://github.com/ysbc1247/pharmacy_frontend/actions/runs/35740479933); hosted `release.json` identifies UAT and its dedicated API. Separate PharmNote UAT **1.0.19 (2)** passed signed-archive identity, upload, Apple `VALID` processing and `IN_BETA_TESTING` for the same three internal testers in [35733759209](https://github.com/ysbc1247/pharmacy_mobile/actions/runs/35733759209). No App Review or public release occurred. Client repositories retain their distinct browser/native acceptance records; TestFlight availability does not prove physical-device installation.

To start this verified generation again from trusted current infrastructure main:

```sh
gh workflow run uat-operations.yml --repo ysbc1247/pharmacy_infrastructure --ref main \
  -f operation=start -f clone_id=uat-20260922-baseline-02 \
  -f image_digest=sha256:b902aaf33d35d3aa3f2faf9107d685eb2bf672a1ba5b7699f3aefe9eaab07f33 \
  -f minutes=60
# Stop and reconcile after a scheduled expiry or before maintenance:
gh workflow run uat-operations.yml --repo ysbc1247/pharmacy_infrastructure --ref main \
  -f operation=stop -f clone_id=uat-20260922-baseline-02
```

The pinned image is the reviewed acceptance image, not an instruction to select the latest unverified image. A later application change requires its own image publication and compatibility checks. Neither command reclones data.

Browser and native acceptance also passed: Arc rendered the authenticated UAT dashboard, and the signed Release iPhone 14 simulator reached its home screen and retained its session after relaunch. Each client created exactly one independently verified UAT session with no corresponding session or new session in main during its check. Both test clients logged out afterward. The mobile run is simulator evidence; physical TestFlight installation remains outside the observed results. Main's subsequent test-only source rollout completed on revision 80 in workflow `35740970713`, and both APIs returned readiness `UP`.

The [implementation merge ledger](evidence/implementation-merges.json) records all 32 implementation/fix PRs, their immediate bases, guarded full head SHAs and merge commits. Documentation acceptance PRs form the final independent review milestone in each repository.


## Operator image package refresh — 2026-09-29

The SMTP infrastructure main check [36528657199](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/36528657199/job/109277157615) passed Terraform checks and the synthetic PostgreSQL clone rehearsal but its refreshed Trivy database found HIGH `CVE-2026-93990` in cached `libexpat 2.8.4-r0`; the scanner reported `2.8.5-r0` as fixed. `apk upgrade --no-cache` prevents APK's own index cache, but Docker can still reuse the entire existing install layer.

The operator Dockerfile now requires `libexpat>=2.8.5-r0`. Both the CI rehearsal and new release image build use the named `runtime` stage with `--no-cache-filter runtime`, retaining the pinned Alpine base digest. CI also builds and exercises `linux/amd64`, matching the published operator architecture. Existing immutable release images are still pulled by digest and scanned before reuse; no vulnerability exclusion, severity reduction, mutable tag overwrite or gate bypass was added.

The rebuilt amd64 image installed `libexpat 2.8.5-r0`, passed a current HIGH/CRITICAL Trivy scan with zero findings, all 15 unit/failure guards, and the real synthetic PostgreSQL clone/rollback rehearsal. Rehearsal containers expose no host ports and are removed on exit. This build correction changes no Terraform resource, live UAT generation, credential, or production task. Main CI must pass before the SMTP configuration apply resumes.


The repair merged as [PR #96](https://github.com/ysbc1247/pharmacy_infrastructure/pull/96), producing infrastructure main `26c1af6b4956946bdfc301d8699931b5f9c9c07b`. [Final CI 36529400190](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/36529400190) passed every job, including the exact rebuilt operator scan and clone rehearsal. The blocked SMTP work then resumed through successful [plan 36529596323](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/36529596323) and [apply 36529869791](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/36529869791). No UAT resource or active/retained clone changed. SMTP runtime adoption remains a separate backend delivery stage; see the [applied checkpoint](../../operations/invitation-smtp/README.md#applied-infrastructure--2026-09-29-1513-kst).


The subsequent SMTP backend rollout and bounded production receipt/activation also passed on 2026-09-29: [backend deployment 36531485669](https://github.com/ysbc1247/pharmacy_backend/actions/runs/36531485669) adopted revision 87, while UAT remained isolated and unchanged. See the [production acceptance record](../../operations/invitation-smtp/README.md#deployed-smtp-and-production-acceptance--2026-09-29). No UAT clone or operator action was invoked to complete the invitation test.

## QA-63–78 operator security recovery (2026-10-06)

Trusted-main stop run37454974450 refused the reused immutable operator image before any operation. Trivy reported8 HIGH package findings for CVE-2026-19553/CVE-2026-82049 across Python3/bytecode packages at3.12.14-r0, fixed in3.12.15-r0. UAT remained off and the expired control journal unchanged.

The scoped recovery requires `python3>=3.12.15-r0` in the existing named runtime stage, retaining the pinned Alpine base and `libexpat>=2.8.5-r0`. A new source commit yields a new immutable image tag; never overwrite the earlier tag or bypass its scan. Local amd64 rebuild installed Python3.12.15, passed15 operator unit/failure tests, non-root/read-only private-volume checks and the real synthetic PostgreSQL clone/rollback rehearsal. The exact rebuilt image passed a fresh HIGH/CRITICAL Trivy scan with0 findings. No existing application database/container or registered host port changed.

The task-owned `qa63-78-uat-security` Buildx builder was removed in a finally block; cleanup confirmed no matching container remained. Evidence is in parent `.artifacts/qa63-78/uat-security-*`. After the guarded recovery merge, retry the trusted stop operation, verify its journal result, then migrate/start only the existing generation using the verified final backend digest.
