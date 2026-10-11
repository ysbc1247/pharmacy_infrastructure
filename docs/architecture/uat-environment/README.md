# UAT environment implementation plan

**Superseded on 2026-10-11:** the owner permanently retired UAT. Current implementation and deployment evidence are in [UAT retirement](../../implementations/uat-retirement/README.md). Main alone retains 0.5 vCPU / 2 GiB; the earlier shared-mode sections below are historical and must not authorize a restart.

Current shared-task option (updated 2026-10-11): the owner accepted cohosting main and UAT without a second billed task, then approved 512 CPU/2048 MiB after UAT exceeded its former 400 MiB limit. The memory increase adds about USD 3.73 per 730-hour month; CPU and task/IP count stay unchanged. When enabled, the [shared-task contract](../../implementations/uat-shared-task/README.md) supersedes the separate-task, bounded-session and independent task-IAM rules in the historical design below. Database credentials, JWT admission and separate mounts remain required; task IAM/network/restarts are shared. Legacy lifecycle operations are blocked in this mode.

Implementation companion: [UAT platform operations](../../implementations/uat-platform/README.md) records the executable workflow, current limits and verification evidence. The dated discovery below is the planning baseline; it is not a statement that these resources are already deployed. The implemented operator uses its own five-version storage-only ECR repository, while application images reuse the backend repository. This preserves application rollback images without a new fixed infrastructure charge.

Current startup policy (2026-10-09): normal UAT startup has no CPU, memory, storage or connection-reserve threshold and does not depend on CloudWatch metric availability. The owner requested removal of the resource-based startup gate. Generation/isolation checks, stable main state, scanned images, the two-connection pool, bounded queries, verified stop schedules and readiness rollback remain required. Capacity thresholds below apply to cloning only; they are not reserved memory for production.

Status: **proposed architecture; not provisioned or deployed**. Prepared on 2026-09-22, Asia/Seoul, from current remote `main` revisions, live read-only AWS inventory, PostgreSQL catalog queries, and official provider documentation. This document is the planning deliverable. It does not authorize or report a Terraform apply, database copy, release, or App Store submission.

## 1. Decision and requirements

Build a private-data UAT environment with its own web deployment, independently deployable API, logical PostgreSQL database, file namespace, credentials, and TestFlight app. Reuse the existing AWS account, region, VPC, RDS instance, Amplify app, EFS filesystem, ECR repository, hosted zone, and VPC Link.

The user confirmed:

- Install a separate **PharmNote UAT** iPhone app alongside PharmNote.
- Avoid new fixed AWS costs; small, minimized usage-based charges are acceptable.
- Copy all current database schemas and data, rather than replacing business data with fixtures.
- Use a subdomain of the existing domain and distribute the UAT app through TestFlight only.

Use **an on-demand UAT Fargate service**, normally at desired count zero. Starting a testing session temporarily incurs compute and IPv4 usage; an independently scheduled stop returns it to zero. This preserves independent backend versions without placing another JVM into the already memory-constrained main task. An ECS service definition is not an always-on compute purchase. It is nevertheless incorrect to describe running UAT as free.

| Surface | Main today | Proposed UAT |
| --- | --- | --- |
| Web | `https://pharm-note.com`, `https://dapharm.pharm-note.com` | `https://uat.pharm-note.com` |
| API | `https://api.pharm-note.com` | `https://uat-api.pharm-note.com` |
| Amplify | Existing app, branch `main` | Same app, deployment branch `uat` |
| Backend | ECS service `backend`, one running task | New service `backend-uat`, zero outside testing; one during testing |
| Database | `pharmnote` | `pharmnote_uat` |
| Database endpoint | Existing private RDS endpoint, TCP `5432` | **Same endpoint and TCP `5432`**, different database and credentials |
| Operator access | Registered tunnel `127.0.0.1:35432` | Same tunnel; select database `pharmnote_uat` |
| iPhone application | `com.ysbc1247.pharmnote` | Proposed `com.ysbc1247.pharmnote.uat`, subject to Apple registration availability |
| Apple distribution | Existing app record | Separate app record and UAT tester group; no public release |

RDS PostgreSQL exposes a port per DB instance, not per logical database. Changing the existing instance port affects main too. A second port would require a separate listener/proxy and would not provide database authorization. Keep the existing instance port and registered operator port. [RDS instance connectivity](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_CreateDBInstance.html), [RDS database support](https://aws.amazon.com/rds/faqs/).

## 2. Verified baseline and gaps

### Source revisions

The infrastructure origin is the private repository `ysbc1247/pharmacy_infrastructure`. GitHub CLI identity was verified as the already active `ysbc1247`; no account or author identity was changed. All four `origin/main` refs were fetched before inspection.

| Repository | Inspected remote main SHA |
| --- | --- |
| Infrastructure | `60c0c6e96b49a9d991a3892d7a11386bb483d1d3` |
| Backend | `8aa6a2fb5eb09cf1c94bbcb50ccf764c721d5d40` |
| Frontend | `1efd3d2ea5ad5e19e6453e8dff9ace136808ad07` |
| Mobile | `4dec81642d27801fcc3d2aab0b122330f7fd4ed9` |

Application inspection used remote-main content, not stale local branches. The main backend checkout had an untracked `.DS_Store`; the mobile checkout had an existing modified `app.json` on `chore/ios-release-1-0-22`; the frontend checkout was on `docs/qa31-courier-request-number`. Those workspaces were preserved.

### Live AWS and PostgreSQL observations

Inspection was performed around 16:20–16:28 KST. The default AWS profile points to a different account and returned no project resources. The repository's documented `theokim-personal` profile was then independently verified as account `876340401311`; all project inventory below uses that profile in `ap-northeast-2`.

| Item | Observed value |
| --- | --- |
| RDS | `pharmnote-prototype-postgres`; PostgreSQL `18.3`; `db.t4g.micro`; Single-AZ; private; encrypted |
| RDS capacity | 20 GiB gp3; autoscaling ceiling 50 GiB; seven-day backups |
| Endpoint | `pharmnote-prototype-postgres.cmdyulfhgkbi.ap-northeast-2.rds.amazonaws.com:5432` |
| Main database size | `24,016,575` bytes, approximately 22.9 MiB; size at inspection, not an archive size |
| Non-system schemas | `public`: 50 tables; `platform`: 3; `marketing`: 1; total 54 |
| Estimated live rows | `public`: 12,372; `platform`: 371; `marketing`: 1; **statistics estimates, not exact counts** |
| Other relation types | Zero user sequences, views, materialized views, and foreign tables at inspection |
| Extensions | `btree_gist 1.8`, `pg_trgm 1.6`, `pgcrypto 1.4`, `plpgsql 1.0` |
| Other catalog checks | Zero large objects, foreign servers, subscriptions, and user-schema security-definer functions |
| Connections | `max_connections=79`; seven-day hourly metrics reached 20 connections |
| Current runtime database identity | `pharmnote_app`, also the RDS master and owner of all 54 tables; `CREATEDB` and `CREATEROLE` true |
| Restricted role gap | The migration-referenced `pharmacy_app` role does not exist on this live instance |
| Row security | Enabled on 46 public and 2 platform tables; none forced; an owner normally bypasses these policies |
| ECS | Cluster `pharmnote-prototype`; service `backend`; desired/running `1/1`; task revision `76`; 0.5 vCPU / 1 GiB |
| Backend image | `sha256:714a01bab5162d7e14365616e8c5086d1a043047ed9072b01e66e974ff8c8b74` |
| Amplify | `d16ioynmcbrec0`; only branch `main`; managed domain `d16ioynmcbrec0.amplifyapp.com` |
| Domain association | `pharm-note.com` reports `AVAILABLE`; individual apex/Dapharm entries returned `verified:false`; this does not establish live DNS/TLS success |
| API Gateway | HTTP API `ktfh931aka`; existing private Cloud Map integration |

Seven days of CloudWatch data, using 168 hourly samples per statistic, showed:

- RDS minimum free storage approximately **17.04 GiB**, CPU average approximately **3.91%**, minimum freeable memory approximately **132.6 MiB**, and CPU credits at 288.
- ECS memory averaged approximately **77.68%** and reached **83.30%**. A CPU maximum briefly exceeded the task's reserved CPU percentage; low average CPU alone is not a capacity guarantee.
- These observations favor reusing RDS storage and running a separate, bounded UAT task. They do not prove the RDS can absorb unbounded testing or cloning load.

PostgreSQL inspection used a read-only transaction, a 15-second statement timeout, and the existing SSM tunnel. No customer rows, passwords, dumps, or signature contents were exported. The temporary tunnel was closed afterward. Exact row counts, content hashes, EFS object inventory, invoice costs, and Apple/Expo account state remain implementation preflight items.

### Source-specific problems the implementation must address

1. Backend `src/main/resources/application.yml` has one datasource but already supports separate `DB_MIGRATION_*` credentials. Preserve a single datasource per process; supply different fixed database URLs to main and UAT.
2. Backend `AuthSessionEntity` stores opaque refresh-token hashes. Changing only the JWT secret does **not** invalidate copied refresh tokens.
3. `UserInvitationEntity` contains usable token hashes and original recipients. Imported invitations must not become usable against UAT or trigger mail.
4. `PrivateSignatureStorage` encrypts files with AES-GCM and uses the relative file key as authenticated additional data. A database-only copy would leave signature references unusable; copying ciphertext and changing the key would also break reads.
5. Frontend `src/auth/tenantHostname.ts` interprets an unknown single-label `*.pharm-note.com` hostname as a tenant. Without an explicit alias, `uat.pharm-note.com` selects tenant `uat`, not the existing `demo` tenant.
6. Mobile `app.config.js` hardcodes the main bundle ID. Its `preview` EAS profile uses internal/ad-hoc distribution, which is not TestFlight distribution.
7. Mobile `scripts/release-ios.sh` uses the production build profile and dispatches `app-store-release.yml` for App Review and automatic public release. **It must never be the UAT release entrypoint.**
8. Existing frontend deployment IAM is scoped to Amplify `main`; existing automatic mobile delivery publishes the `production` update channel. UAT needs separate environment-scoped delivery permissions and targets.

## 3. Target infrastructure and isolation

```mermaid
flowchart LR
  WEB["uat.pharm-note.com"] --> AMP["Existing Amplify app / uat branch"]
  APP["PharmNote UAT / TestFlight"] --> API["uat-api.pharm-note.com / UAT HTTP API"]
  AMP --> API
  API --> LINK["Existing VPC Link"]
  LINK --> DISC["New UAT Cloud Map service / existing namespace"]
  DISC --> TASK["backend-uat / 0 or 1 Fargate task"]
  TASK --> DB["Existing RDS:5432 / pharmnote_uat"]
  TASK --> FILES["Existing EFS / UAT generation access point"]
  TASK --> PARAM["UAT runtime configuration and credentials"]
  MAIN["Existing main backend"] --> MAINDB["Same RDS:5432 / pharmnote"]
```

### Resource ownership

| Reuse unchanged in purpose | Add without a standing compute commitment | Explicitly excluded |
| --- | --- | --- |
| VPC, public/private subnets, internet gateway | UAT ECS service and task definition, normally stopped | Another RDS instance, snapshot-restored instance, read replica |
| Existing HTTP API VPC Link | Separate UAT HTTP API, integration, stage and API mapping | ALB/NLB, NAT gateway, bastion, RDS Proxy |
| Cloud Map private namespace | UAT service registry, populated only by ECS | Another hosted zone or registered domain |
| RDS instance and allocated volume | Logical database, owner/runtime/migration roles | RDS port change or publicly accessible database |
| EFS filesystem and mount targets | Generation-specific UAT access point and POSIX namespace | Mounting the main signature root into UAT |
| Amplify app | `uat` branch and additional domain mapping | Always-on UAT task or automatic capacity upgrade |
| ECR, AWS account, GitHub runners | Exact UAT task/execution/deploy roles, log groups | New Secrets Manager secret or customer-managed KMS key by default |

Keep these additive resources in the existing `environments/prototype` Terraform root, behind an explicit `uat_enabled` option defaulting to false. A second full copy of the environment directory risks recreating RDS/network resources. Preserve existing Terraform resource addresses; add outputs for UAT service, API URL, Amplify branch, parameter paths, and file access point. Do not put the database data plane or dump execution into Terraform provisioners.

Use a separate API Gateway HTTP API so CORS, throttling, logs, and integrations are independent. It can reuse the existing VPC Link and target a **different** Cloud Map service in the existing namespace. Each ECS service registers its own tasks. Do not register UAT tasks in the main service discovery pool or route using a client-supplied environment header. [AWS private integration documentation](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-develop-integrations-private.html).

Use a separate UAT security group: inbound TCP 8080 only from the existing VPC Link group; RDS TCP 5432 and EFS TCP 2049 only through their private groups; HTTPS for required AWS endpoints; VPC DNS. Add the exact UAT group to RDS/EFS ingress. Keep task public IP allocation for outbound AWS access instead of adding NAT; inbound internet access stays blocked. Container port 8080 is internal to each task network and does not change any registered Mac host port.

### Database roles and credentials

- Retain the existing master credential for controlled operator/bootstrap access only. Do not copy it into UAT.
- Establish `pharmnote_main_runtime` and `pharmnote_uat_runtime` as separate login roles with no ownership, `CREATEDB`, `CREATEROLE`, superuser, bypass-RLS, or cross-environment memberships.
- Use separate non-login owners and separately controlled migration identities for each database. Runtime credentials receive only required schema/table/sequence/function privileges. Default privileges must name the actual object owner and cover `public`, `platform`, and `marketing`.
- Revoke default `PUBLIC CONNECT` for the two application databases and explicitly retain required main/operator access before testing denial. PostgreSQL roles are instance-wide: a new username alone does not deny connections granted through `PUBLIC`.
- Remove unintended `PUBLIC` schema creation and function execution where appropriate after inventory. Check effective privileges and inherited memberships; never blanket-revoke rights without retaining the known main/operator contract.
- Migrate main away from its owner credential as its own reviewed milestone, using current split-role integration tests and live role verification. Existing changesets hardcode `pharmacy_app`; introduce an explicit grant reconciliation mechanism without editing already-applied migrations.
- Restrict UAT credentials to UAT. Test that UAT cannot connect to main or create databases/roles, and that main runtime cannot connect to UAT. Owners and approved operators remain privileged; sharing one RDS is not an administrative or failure-domain boundary.
- Use Standard SSM `SecureString` parameters with the existing AWS-managed SSM key for new small credentials/configuration, exact parameter ARNs in the ECS execution role, and no broad application permission to read parameters. Standard tier avoids a new recurring secret/key fee; API/KMS usage can still cost money. Do not enable advanced tier, high throughput, or a new KMS key implicitly. [Parameter tiers](https://docs.aws.amazon.com/systems-manager/latest/userguide/parameter-store-advanced-parameters.html).
- Keep secret values out of Git, plan output, CI logs, artifacts, and shell arguments. Terraform manages parameter/IAM metadata without taking ownership of out-of-band secret values; the reviewed implementation must explicitly resolve provider/state handling so a future apply cannot overwrite a rotated value.

### Runtime safeguards

UAT starts with a fixed database allowlist and explicit environment identity. Before readiness succeeds, verify account/endpoint, `current_database()`, `current_user`, expected clone generation, issuer, signature access point, and configured UAT URLs. A main database URL, main JWT key/issuer, main storage mount, missing generation, or unconfigured cutoff must fail startup. Do not fall back to the main API or database when UAT is offline.

Start with a UAT Hikari maximum pool of **2**, minimum idle **0**, bounded connection acquisition, 15-second ordinary-query timeout, 2-second lock timeout, and a short idle-in-transaction timeout. These are proposed initial limits to validate, not observed configuration. Ensure the connection budget includes both services, rolling overlap, clone workers, operators, and RDS reserved connections. Keep at least 20 connections of reserve below the observed limit of 79. Do not run performance/stress tests against this shared RDS.

UAT may explicitly enable the prototype passwordless-admin shortcut for the fixed `demo`/`admin` identity, provided the configured administrator UUID is in the generation tester allowlist. Keep normal password login and tenant authorization, and require the same allowlist on all session issuance and token use; preserving copied passwords must not make every main user a UAT tester. The shortcut remains a publicly reachable demonstration entry point, not proof of the caller's identity. Keep it scoped to the approved test environment, exact frontend origins, active unlocked administrator, rate limit and audit. Never embed a password in a client. Public inquiry, exports, activation, and other unauthenticated paths must still target UAT and have appropriate tester access/rate limits. CORS is not authentication.

Give the UAT task role no SES send permissions and no main secrets or main EFS access. Initially keep invitation delivery disabled with truthful failure/delivery-disabled UI. A later invitation acceptance test can use a specifically allowlisted verified test mailbox and reviewed sender policy. Never redirect every copied recipient to a real send, falsely mark a disabled send successful, or log activation tokens. Audit all scheduled work, retry queues, external adapters, push tokens, and webhooks before launch; disable or sandbox each UAT side effect.

## 4. Exact clone and refresh protocol

### Meaning of exactness

The baseline is a **point-in-time logical copy**, not a continuously synchronized replica. Preserve all non-system schema objects and table rows, including identifiers, timestamps, audit history, password hashes, Liquibase history, technical auth records, and `marketing` data. Do not export only `public`, skip awkward tables, rerun demonstration seed data, or silently mask business fields.

System catalogs, physical page layout, object OIDs, execution statistics, environment database name, database ownership/ACLs, connection credentials, and cryptographic ciphertext are not required to be byte-identical. Record these expected environment differences explicitly. Apply later candidate migrations only after the baseline comparison passes; UAT writes and migrations then intentionally diverge. Refresh only on a deliberate operator request, never on every code deployment.

The current 54-table inventory is an observation, **not a hardcoded future allowlist**. Every clone rediscovers tables, partitions, extensions, constraints, indexes, functions, triggers, RLS policies, default grants, collations, database settings, sequences, large objects, and any newly introduced external dependencies. Abort on unhandled objects instead of excluding them. Global roles are reviewed and mapped; do not restore `pg_dumpall --globals-only` into the same shared instance.

### Phase A: preflight and protected destination

1. Acquire a per-environment clone lock with a unique operation ID. Record operator, UTC/KST time, source database identity, exact backend/frontend/mobile SHAs, deployed image digest, PostgreSQL/client versions, and migration checksum inventory. The installed local `pg_dump`/`psql` were 18.3 during planning; reverify before execution.
2. Require source database exactly `pharmnote`, destination prefix exactly `pharmnote_uat_candidate_`, the expected AWS account/instance, and unequal source/destination. Reject production aliases, blank values, user-provided arbitrary database names, and reconnecting archive commands.
3. Start the documented SSM tunnel on **35432** after checking the complete global port registry and current listener ownership. Do not select a fallback port or launch a second RDS. Do not use `--start-service` or `--refresh-task` unless that service action is separately intended.
4. Measure source size, expected restored indexes, file bytes, current active/retained UAT generations, WAL/temp overhead, backups, and live resource headroom. Require at least `candidate estimate + WAL/temp reserve + 5 GiB` free, with the estimate based on measured bytes. Do not rely on autoscaling as a safety margin: additional allocated RDS storage is billable and cannot simply be shrunk after deleting the copy.
5. Create a fresh candidate database from `template0` with compatible encoding/locale/collation and a dedicated UAT owner, using a controlled operator connection. Deny application access while restoring. Never restore over `pharmnote`, the active UAT database, or an arbitrary existing database.
6. Use a source identity able to read every tenant and object; ordinary RLS-filtered exports must not silently produce partial data. The current owner can bypass RLS, so record that privileged read explicitly. Future restricted exporters must fail if full-data access is unavailable.

For the implemented clone, validate the RDS certificate with the current AWS CA bundle and `sslmode=verify-full`. Through the local tunnel, use the real RDS hostname for certificate verification and `hostaddr=127.0.0.1` with port 35432 for transport. Keep passwords in a protected temporary credential mechanism, never embedded in printed DSNs. The planning inspection used the current tunnel runbook's `sslmode=require`; it did not establish certificate-hostname verification.

### Phase B: consistent capture

For exact DB/file consistency, schedule a short, explicit **main write fence**: pause all writers and schema deployments, drain in-flight writes, and keep read service available where safe. This requires an implemented maintenance control; merely setting a flag in one process does not fence old tasks, operators, or background jobs. Rehearse and measure the pause before first use.

With the fence verified, open a `REPEATABLE READ, READ ONLY` transaction and export its snapshot. Record a server timestamp after writer drain as the clone cutoff. Keep the exporting transaction alive while one `pg_dump` and the source verification worker import that same snapshot. Collect exact counts and deterministic per-table/per-chunk SHA-256 fingerprints through a canonical row serialization with stable ordering and duplicate preservation. Compare source and destination fingerprints; do not compare the restored database with a later changing main database.

Use a full custom-format archive and initially one dump/restore worker to limit RDS load. Bound lock waits; abort rather than waiting behind a deployment. Sequences are not transactional in the same way as table snapshots; preserve their captured state under the write fence if any are introduced. Large objects must be included. Extension-owned system objects are recreated by their verified extension versions. [PostgreSQL dump](https://www.postgresql.org/docs/18/app-pgdump.html), [snapshot functions](https://www.postgresql.org/docs/18/functions-admin.html).

Capture every referenced signature under the same fence. Only release the fence after the archive, source manifest, sequence state, and referenced file capture are complete. A failure must release only this operation's fence, preserve failure evidence, and keep UAT unavailable; never leave main blocked by a crashed clone worker. Use a watchdog and a tested timeout/recovery path. The snapshot exporter must remain alive until every dependent reader finishes.

Store the archive and manifest in an access-restricted encrypted location outside Git, the public website, CI artifacts, and ordinary logs. Record archive SHA-256 and byte count. Prefer an encrypted local scratch volume on the existing trusted runner for the small initial clone; stream where practical. If durable cloud archive retention is needed, use a reviewed private encrypted prefix separate from Terraform state and include its storage/transfer cost. Compression alone is not encryption.

### Phase C: restore and verification

Restore into the empty candidate using explicit destination credentials, owner mapping, `--no-owner`, `--no-acl`, `--exit-on-error`, and `--single-transaction`. Do not combine a single transaction with parallel restore; do not use `--create`, `--clean`, or disable constraints to conceal errors. Preflight extension privileges and treat every warning/error as a reviewed result. Rebuild the intended UAT grants/default privileges after restore rather than inheriting main role names. [PostgreSQL restore](https://www.postgresql.org/docs/18/app-pgrestore.html).

Verify before any application traffic or migration:

- Every discovered schema, table/partition, column/type/default/nullability, enum/domain, index, constraint, function/trigger, and RLS policy matches after the explicit ownership/ACL normalization.
- Exact table counts and chunk fingerprints match the exported source snapshot, including zero-row tables, technical tables, nulls, bytea, JSON, Korean text, timestamp precision, and duplicate rows. Use a stable binary/canonical serializer, not unordered string aggregation or locale-dependent concatenation.
- Sequence values and identity behavior match if present; never lower a generator below imported IDs. Large-object counts/content match if present.
- Liquibase changeset IDs/authors/checksums match. An observed unlocked changelog-lock row is required; no migration is running during capture. Run candidate migrations explicitly only after recording the exact baseline, and keep baseline versus post-migration results separate.
- Foreign keys/checks are validated; RLS/tenant separation and intended runtime grants work. No source-side FDW, subscription, database link, scheduler, or privileged function can cause main writes.
- Existing application ledger invariants, inventory balances, receivables, purchase state, and signature references reconcile against the source snapshot. Their domain tests complement full-data fingerprints; they do not replace them.

### Phase D: signature files and copied credentials

The database contains signature references but EFS holds the encrypted contents. Create a UAT generation directory and access point on the existing filesystem, with its own enforced POSIX identity and root. A controlled copy worker may read main files and write the candidate generation; its credentials and mounts are never carried into the UAT runtime task.

For each referenced file, decrypt using the main key, verify the stored plaintext SHA-256, and re-encrypt using a new UAT key while preserving the exact relative path as AES-GCM additional authenticated data. Never persist plaintext files or print their contents. Ciphertext and nonce will change; database references and plaintext content stay identical. Verify destination decrypt/hash and restrict the UAT task role to the UAT access point. Do not share the main key or let UAT delete main files.

Preserve imported auth/invitation rows unchanged at baseline. Add UAT-only admission cutoffs, e.g. `AUTH_SESSION_NOT_BEFORE` and `INVITATION_TOKEN_NOT_BEFORE`, set from the clone manifest's server timestamp. Deny copied sessions/invitations whose creation precedes or equals the cutoff; require fresh UAT login and newly issued UAT invitations. Apply this before refresh rotation or activation writes, including validate/complete endpoints. Do not rely on JWT rotation to protect opaque refresh tokens. Verify that every imported auth/invitation creation timestamp is at or before the cutoff; a future-dated imported row blocks this admission strategy until explicit generation-bound verification is implemented. Fresh UAT issuance must use server-consistent time and be later than the cutoff. A refresh advances the cutoff and forces UAT testers to sign in again.

Use a new UAT JWT signing key and issuer; prove cross-environment access tokens are rejected in both directions. Before opening UAT, prove a copied main refresh token and invitation token cannot mutate the UAT copy. If the timestamp-based admission implementation cannot prove this, introduce explicit environment/generation-bound token verification; do not silently edit or delete copied records to hide the gap.

### Phase E: promote, retain and recover

1. Verify all candidate gates, disable UAT requests, stop UAT tasks, and ensure no UAT connections/jobs remain. Main stays running.
2. Record a durable promotion journal. With a maintenance connection outside the target database, rename the old UAT database to its generation name and the verified candidate to stable `pharmnote_uat`; update the runtime manifest, cutoff, signature access point/key reference, and pinned task definition together as a coordinated maintenance operation. Database rename, file configuration, and ECS replacement are **not one atomic transaction**.
3. Start the UAT task only after all references agree on the generation. Readiness must compare database identity and generation metadata before API traffic is admitted. Record database OID in the external manifest to distinguish renamed generations.
4. Keep the previous UAT database/file generation access-restricted for a proposed 48-hour rollback window, subject to the measured storage budget. Protect it from normal tasks. Cleanup is a separate, explicitly scoped operation naming the generation; never wildcard-delete `pharmnote*` or the EFS main root.
5. If cutover fails, stop UAT, inspect the journal, restore the previous UAT name/configuration/key and task digest, and revalidate. Main is never a restore destination. Reverting application code after incompatible UAT migrations requires the prior UAT database generation, not merely an older container.
6. Retire encrypted scratch archives after the agreed short retention and preserve only redacted evidence. No automatic periodic re-clone: it would erase tester changes and change the acceptance baseline unexpectedly.

RDS automated backups remain instance-level recovery. Restoring a snapshot/PITR normally creates an instance and is not the refresh mechanism under this cost constraint. Keep logical UAT rollback separate from main disaster recovery.

## 5. Web delivery

- Add Amplify branch `uat` to the existing app and map exact hostname `uat.pharm-note.com` to it. Extend the current domain association instead of creating a competing association. Preserve apex and Dapharm mappings.
- Extend/replace the frontend certificate in `us-east-1` using create-before-destroy and retain all existing SANs; add a separate non-exportable Regional ACM certificate for `uat-api.pharm-note.com` in Seoul. Reuse the existing Route 53 zone and retain validation records. Avoid replacing the live API certificate unnecessarily.
- Build the web artifact with `VITE_API_BASE_URL=https://uat-api.pharm-note.com`. Verify the emitted bundle rather than relying only on CI variables. Do not overwrite repository-global main settings.
- Explicitly map `uat.pharm-note.com` to the copied internal `demo` workspace; test normalization and reject unsupported environment hostnames. Environment and tenant are different concepts.
- Keep existing SPA HTTP-200 rewrites. Verify direct login and representative deep links, assets, browser refresh, and session persistence.
- Display a persistent UAT marker and clone/build identity; use a clear offline/testing-window state when the API is stopped. Never silently fall back to main or show “saved” when UAT is unavailable.
- Allow only UAT web origins in the UAT API/backend CORS configuration, including its managed Amplify URL if used for verification. Retain Authorization, Content-Type, Idempotency-Key, If-Match, X-Correlation-Id, and X-Tenant-Subdomain behavior. Do not add an environment header that selects a database.
- Use hostname-scoped browser storage/cookies and prevent parent-domain cookies that cross environments. Add `noindex`/robots guidance; this is discoverability control, not access control.
- Give the UAT deployment role access only to the same app's `uat` branch/deployments/jobs. A UAT deploy must be denied when pointed at branch `main`.

## 6. Separate TestFlight app

Create a separate Apple Bundle ID/app record for proposed `com.ysbc1247.pharmnote.uat`, display name **PharmNote UAT**, its own App Store Connect numeric app ID, and a restricted UAT tester group. The existing app ID `6803396047` is the main app and must be rejected by UAT submission guards.

Change mobile configuration to an explicit `APP_VARIANT=uat` build variant with distinct bundle/package identifiers, display name/icon treatment, URL scheme, secure-storage identity, and API URL. Keep the main variant unchanged. Use a separate EAS project where the existing account plan permits, and a dedicated `uat` channel/runtime identity; if using the same project, enforce both variant-specific runtime versions and channel/branch restrictions. Never publish a UAT update to `production`. [Expo variants](https://docs.expo.dev/build-reference/variants/), [EAS Update environments](https://docs.expo.dev/eas-update/how-it-works/).

Add an EAS `uat` build profile with `distribution: "store"`, explicit UAT configuration and auto-incremented iOS build numbers, plus a `submit.uat.ios.ascAppId` for the new app. The EAS environment label can use the existing `preview` environment if account features require it; the build's distribution remains `store`. Expo internal/ad-hoc distribution is not a TestFlight build. [EAS profiles](https://docs.expo.dev/build/eas-json/).

Provide a dedicated UAT release command/workflow that validates bundle ID, app ID, API URL, EAS project, channel, runtime version and source SHA, builds iOS, and uploads the exact build to TestFlight. It must never call `scripts/release-ios.sh`, dispatch `app-store-release.yml`, select a public App Store version, or enable automatic public release. Keep API submission credentials scoped to the UAT app where Apple account permissions support that scope.

Apple upload, processing, tester assignment, and successful installation are separate gates. Internal testing supports eligible App Store Connect users; external testers may require TestFlight Beta App Review. Beta review is separate from public App Store release. Builds expire after 90 days. Do not grant ordinary external testers staff-level account access just to avoid beta review. [Apple TestFlight overview](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/), [internal testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers).

The requested Arc browser is not a supported selector in the loaded Browser skill, so Apple live account state was **not inspected** and no substitute browser was used. Bundle availability, Apple team permissions, existing certificates, tester membership, the new app ID, EAS quota, and app installation remain preflight/implementation evidence. No TestFlight public link exists yet. Use the user's Arc session through an available supported interface when executing that step, or have the user perform the Apple account action; do not invent an app ID.

## 7. Usage cost and operating window

### Incremental estimate, not an invoice

AWS Price List API rates were retrieved on 2026-09-22 for Seoul Linux/x86 Fargate; offer effective date 2026-07-01:

| Usage | Verified rate | Evidence |
| --- | ---: | --- |
| Fargate vCPU | $0.04656 / vCPU-hour | `AmazonECS`, SKU `DS579H2QDYXPJDKE`, `APN2-Fargate-vCPU-Hours:perCPU` |
| Fargate memory | $0.00511 / GiB-hour | `AmazonECS`, SKU `KJE68NNYFF2BQG98`, `APN2-Fargate-GB-Hours` |
| Public IPv4 | $0.005 / address-hour | [AWS VPC pricing](https://aws.amazon.com/vpc/pricing/) |
| Cloud Map registration | $0.10 / resource-month, usage-dependent | [AWS Cloud Map pricing](https://aws.amazon.com/cloud-map/pricing/) |

For one 0.5-vCPU / 1-GiB UAT task with one public IPv4:

`compute + IPv4 = H × (0.5 × 0.04656 + 1 × 0.00511 + 0.005) = H × $0.03339`

| Additional UAT task hours/month | Compute + IPv4 estimate |
| --- | ---: |
| 0 | $0.00 |
| 40 | $1.34 |
| 80 | $2.67 |
| 160 | $5.34 |
| 730, accidentally left on | $24.37 |

These subtotals exclude Cloud Map discovery/registration, API requests, logs, storage/backups, transfer, KMS calls, tax, discounts and credits. Include image-download/startup time, deployment overlap, failed tasks, and clone/migration workers in actual billed hours. Do not label $1.34 as the whole bill. [Fargate billing](https://aws.amazon.com/fargate/pricing/).

| Component | Expected incremental cost boundary |
| --- | --- |
| Existing domain/zone | No additional domain registration or zone fee; DNS query usage can increase |
| Non-exportable ACM certificates | No certificate charge for supported AWS integrations; do not request exportable/private certificates |
| Amplify UAT branch | Static artifact storage and transfer remain billable; use existing runner/manual upload to avoid Amplify build minutes |
| RDS logical database | No new instance charge; uses existing allocated storage, connections, CPU and backup budget; storage autoscaling/CPU-credit surplus can increase the bill |
| Existing EFS | Copied signatures and backups add usage even while UAT compute is stopped |
| SSM Standard parameters | No advanced-parameter recurring fee; applicable request/KMS usage remains |
| API Gateway/Cloud Map/logs | Metered requests, discovery and retained log bytes; avoid paid health checks, detailed metrics, or new standing monitoring resources by default |
| Apple/Expo | Reuse existing memberships/plans; verify build/update quotas before assuming no additional charge |

Official pricing references: [Amplify](https://aws.amazon.com/amplify/pricing/), [Route 53](https://aws.amazon.com/route53/pricing/), [ACM](https://aws.amazon.com/certificate-manager/pricing/), [RDS PostgreSQL](https://aws.amazon.com/rds/postgresql/pricing/), [API Gateway](https://aws.amazon.com/api-gateway/pricing/), [Systems Manager](https://aws.amazon.com/systems-manager/pricing/).

### Start/stop contract

- UAT defaults to stopped. An operator start specifies the tested manifest and a bounded duration, initially a proposed maximum of four hours.
- Scaling to zero leaves the database and static web intact. API requests while stopped must yield an honest unavailable response in both clients; API Gateway discovery failures must never cause a retry against main. This design requires planned test sessions and is not an always-available UAT API.
- Before starting compute, create and verify a one-time EventBridge Scheduler stop for exactly `backend-uat` with an exact-resource role allowed only `ecs:UpdateService` to desired count zero. Include Scheduler request usage; no always-running controller is needed.
- Serialize start/extend/stop operations. A renewed session must replace/cancel its prior stop safely so an old stop cannot terminate a new test session. Record generation/session identity and verify the schedule before accepting the extension.
- Start only the pinned UAT task definition. Wait for readiness and database/manifest agreement before displaying “available”. Keep main service count and image unchanged.
- At expiry or manual stop, prevent new UAT work, allow a bounded drain, stop UAT tasks, verify running count zero and Cloud Map deregistration, and record the final state. Never stop main or the shared RDS.
- The scheduled stop must survive a laptop or CI disconnection. A short workflow timeout/finally block alone is insufficient. Scheduler failure requires a visible action and operator stop; do not describe the schedule as a hard billing cap.
- Keep static web access available with an honest offline message while API compute is stopped. No promise of immediate automatic wake on user requests is included.

## 8. Implementation milestones and PR dependency plan

The planning milestone is `docs/uat-environment-plan` → `main`. Implementation proceeds in the following repository-local stacks; cross-repository dependencies are delivery gates, not cross-repository PR bases. Branch creation and passing local checks are not resource-provisioning evidence.

| Repository / branch | Immediate PR target | Success criterion |
| --- | --- | --- |
| Infrastructure `feat/uat-platform-foundation` | `docs/uat-environment-plan` | Conditional UAT network/service/API/Amplify/IAM/storage declarations; zero new RDS/zone/NAT/ALB; normally stopped task |
| Infrastructure `feat/uat-clone-lifecycle` | `feat/uat-platform-foundation` | Guarded clone/verify/promote/rollback commands and expiry-controlled start/stop; all destructive targets explicit |
| Infrastructure `test/uat-platform-isolation` | `feat/uat-clone-lifecycle` | Terraform mock tests and operator failure tests: no main replacement, no wrong-target restore, protected stop scope |
| Infrastructure `docs/uat-platform-operations` | `test/uat-platform-isolation` | Both existing topology languages and both cost ledgers synchronized; implementation runbook and repository rules agree |
| Backend `feat/uat-database-role-contract` | Updated `main` | Main/UAT owner/runtime/migrator grants, privileged startup removal, append-only migration compatibility |
| Backend `feat/uat-runtime-guards` | `feat/uat-database-role-contract` | Fixed-environment startup checks, copied-token cutoffs, tester access, safe delivery adapters, maintenance fence and signature-copy contract |
| Backend `test/uat-runtime-isolation` | `feat/uat-runtime-guards` | Real PostgreSQL cross-database, RLS, token, signature and side-effect tests with duplicate tenant/user IDs |
| Backend `docs/uat-runtime-contract` | `test/uat-runtime-isolation` | Runtime/migration/deployment contract and AGENTS rules; exact file/command ownership |
| Backend `feat/uat-runtime-delivery` | `docs/uat-runtime-contract` | Explicit bounded main migration task; tested/scanned UAT image publishing without service mutation |
| Backend `test/uat-delivery-guards` | `feat/uat-runtime-delivery` | Real restricted main/UAT application writes, database separation, tenant reset and maintenance-lock exclusion |
| Frontend `feat/uat-web-configuration` | Updated `main` | UAT API/tenant mapping and protected `uat` deployment target; emitted bundle verification |
| Frontend `feat/uat-web-status` | `feat/uat-web-configuration` | Visible environment/generation, honest offline state; application code separate from styling commits |
| Frontend `test/uat-web-delivery` | `feat/uat-web-status` | Hostname, session, deep-link/CORS and target-isolation tests plus docs/rules |
| Mobile `feat/uat-app-variant` | Updated `main` | Separate identity, storage, API, name, runtime and update channel |
| Mobile `feat/uat-app-status` | `feat/uat-app-variant` | Visible UAT banner, safe-area handling and honest offline messages |
| Mobile `feat/uat-testflight-delivery` | `feat/uat-app-status` | Dedicated UAT build/upload workflow with explicit app-ID/bundle/channel guards and no App Review dispatch |
| Mobile `test/uat-app-isolation` | `feat/uat-testflight-delivery` | Main/UAT coexistence, offline/API isolation, OTA separation, submission guard tests and docs/rules |
| Mobile `fix/uat-release-dependencies` | `test/uat-app-isolation` | Compatible XML/YAML security patches, unchanged audit policy, repeatable native simulator build and login evidence |

Split non-trivial client API wiring, UI, styling, tests and docs further if implementation scope requires it; do not flatten the stacks. Update each affected repository's AGENTS and durable implementation documentation as the corresponding behavior is introduced. Keep generated secret/data artifacts out of these stacks. Merge only on an explicit merge instruction, tip to base with merge commits and fresh full-SHA guards.

### Execution order and rollback checkpoints

1. Implement and locally validate role/grant changes and UAT guard contracts; keep UAT disabled. Rehearse clone and file handling against an isolated local test instance using the registered project ports only.
2. Review the Terraform plan and exact privilege transition. Preserve main resource addresses and deny unexpected replacements. Apply only through the explicit protected apply action, initially with UAT enabled and main enforcement disabled.
3. Provision UAT metadata/resources at desired count zero. Run `prepare-main-role` to create restricted main credentials, deploy the explicit backend migration entry point, then enable main runtime enforcement and deploy that runtime configuration.
4. Prove main still functions with restricted credentials and the maintenance control; retain the prior task/credential mapping. Changes to main authorization require a specific deployment checkpoint. UAT clone/start verify the actual stable restricted main deployment.
5. Execute the full baseline clone and file verification; publish the exact clone manifest only after all comparisons pass.
6. Promote the verified exact baseline, start a bounded UAT session, deploy matching pinned API/web artifacts, and verify cross-client effects. This first release preserves main's exact schema; a future UAT schema-evolution job requires its own explicit implementation and approval scope. Route traffic only after UAT readiness passes.
7. Register/configure the Apple UAT app, build and upload its exact candidate, verify processing/tester installation, and capture physical-device evidence.
8. Complete the acceptance matrix, retain rollback evidence, and stop the UAT task at session end. Promote code to main through the normal reviewed delivery process; never copy modified UAT business data back into main.

## 9. Acceptance gates

| Gate | Required evidence | Failure behavior |
| --- | --- | --- |
| Infrastructure/cost | Saved reviewed plan, existing/new resource inventory, unchanged RDS instance/port/capacity, no standing UAT task | Do not apply unexpected additions/replacements/upgrades |
| Full clone | Same-snapshot exact counts/fingerprints; schema/constraint/RLS/extension inventory; all 54 currently observed tables plus future discovered objects | Keep candidate inaccessible; main remains source only |
| Files | Every referenced signature decrypted/hash-verified and independently readable under UAT key/access point | Do not open UAT with broken/missing references |
| DB authorization | Separate runtime logins, effective grants, denied cross-database connects, tenant RLS tests under non-owners | Block launch; do not “fix” by granting owner/admin |
| Auth/side effects | Cross-environment JWT rejection; copied refresh/invitation denial; fresh UAT login; no main email/file/queue actions | Stop UAT and retain evidence |
| Web | Correct emitted API URL, explicit demo tenant mapping, HTTPS/deep links/CORS, marked UAT/offline states | Keep branch unpublished or in maintenance |
| Native | Distinct installed app next to main; real UAT request/response and persisted UAT effects; separate secure storage/OTA | Upload alone is not acceptance |
| Capacity | Two-connection UAT pool; measured main latency/errors/connections/memory during clone and small UAT load | Pause UAT/clone; no automatic RDS or ECS capacity increase |
| Lifecycle | Stop schedule independently verified; expiry actually reaches zero running tasks and removes registration | Operator stop and visible failure; never claim guaranteed zero spend |
| Release provenance | Infra/app SHAs, API image digest, schema/migration fingerprint, clone ID, web artifact hash, Apple build/app ID, EAS runtime/channel | Any missing field keeps the run incomplete |

The original planning heuristics proposed low-memory and other resource thresholds for both clone and UAT. The 2026-10-09 startup policy supersedes that proposal for ordinary UAT sessions: resource metrics do not decide whether a session may start. Database cloning retains its distinct capacity preflight, documented in the implementation companion. Investigate actual readiness failures or production degradation; never resize automatically. The shared database has no memory reservation per environment, so bounded queries and sequential restore remain important even though the dataset is small.

Representative business acceptance must include login/refresh/roles, product/account lookup, Visit sale plus signature, Courier request/shipping, purchase receipt/reversal, inventory/receivable reconciliation, and invitation behavior within its approved sandbox. Capture the actual shipping web/native request, correlation ID, response, and committed UAT ledger/database effects. Use before/after assertions on main business rows to prove those UAT actions did not change main. Label simulator and physical-device evidence separately.

## 10. Validation and remaining decisions

Planning evidence obtained: fresh remote-main source inspection; AWS identity/RDS/ECS/Amplify/API inventory; seven-day CloudWatch observations; read-only database size/catalog/role checks; pricing API verification; official AWS/PostgreSQL/Expo/Apple documentation. No Terraform plan against remote state, apply, clone, migration, resource creation, main data mutation, deployment, or Apple submission was performed.

Before implementation begins, resolve these concrete preflight items:

- Apple Bundle ID availability, UAT app ID, internal versus external tester roster, and EAS account/project quota.
- Measured file-copy size and a rehearsed maintenance duration; the exact write-fence window cannot be promised from database size alone.
- The approved tester allowlist, initial test-session duration, optional email test recipients, and retained-clone/archive lifetime.
- Current branch protections/environment capabilities and exact GitHub/AWS roles; do not assume environment-secret isolation exists solely because an environment is named `uat`.
- Current DNS/TLS readiness and account-level price/credit effects. The existing cost ledger contains historical estimates and must not be reused as a current invoice.

### Local validation of this planning change

| Check on 2026-09-22 | Result |
| --- | --- |
| Local Markdown links, code fences, source-revision inventory | Passed |
| Mermaid parser with DOM support | Passed |
| Terraform 1.15.2 recursive formatting | Passed |
| Bootstrap initialize without backend, validate, mock tests | Passed; 2 tests |
| Prototype initialize without backend, validate, mock tests | Passed; 4 tests |
| Tunnel shell syntax, ShellCheck, help and regression tests | Passed |
| Actionlint and recursive TFLint | Passed |
| Trivy HIGH/CRITICAL configuration scan | Passed; zero findings at those severities |
| Read-only tunnel prerequisites on intended AWS profile | Passed; temporary inspection tunnel closed |

The first prototype initialization encountered an existing cached remote-backend configuration and an S3 403 under the default profile. Validation was rerun successfully with a fresh temporary `TF_DATA_DIR` and `-backend=false`, leaving the existing backend configuration/state intact. These tests validate the **existing infrastructure baseline and the documentation change**, not the proposed UAT resources or acceptance cases. No new test suite was added to make a plan appear implemented.

Runtime implementation, passing CI, merge, Terraform apply, database readiness, UAT web availability, TestFlight processing/installation, official acceptance, and public App Store availability remain distinct statuses. Public App Store release is outside this UAT design.
