# Scoped repository rules

Read the sections applicable to the files, feature, runtime or claim being changed. These are mandatory repository rules, not optional examples. Paths in code spans are repository-root relative. Current direct user instructions and the concise working agreement govern precedence.

UAT is permanently retired by the 2026-10-11 decision. Any older UAT launch, fixture, clone, delivery or routing step below is historical and inactive without explicit reactivation authority. Main-environment isolation, cleanup and other still-applicable constraints remain binding.

<a id="section-1"></a>

## Permanent UAT retirement

- The owner retired UAT on 2026-10-11. Keep `UAT_RETIRED=true`, `UAT_SHARED_TASK_ENABLED=false` and `UAT_SHARED_ROUTING_ENABLED=false` in both protected infrastructure environments. Keep `UAT_ENABLED=true` only to retain stored generations and existing resources; standalone desired count stays zero and the UAT API has no route, stage or domain mapping. Remove the stage and mapping as well as the final route: AWS cannot auto-deploy an API with no valid routes and can otherwise keep the old deployment serving. Do not revive UAT as part of QA, Notion batches, application delivery or rollback without an explicit owner request to reactivate it.
- Main runs alone at 512 CPU units/2048 MiB, with a 1792 MiB application container, existing 224 MiB heap, 20/2 Tomcat threads and the tunnel's 16 MiB reservation. Keep one-task deployments, the restricted main database identity and private main EFS mount. UAT process, gateway, mounts and credential grants must be absent from the main task.
- Apply the main-only template and retirement guard before trusted-main `retire-uat.yml`. Preserve the deployed immutable main image and require a verified active main-only fallback with the same image. Never recover to a shared revision. Verify ECS, public main readiness, UAT route removal and the `retired` control journal; Terraform apply alone does not deploy the runtime-owned task revision. See `docs/implementations/uat-retirement/README.md`. The historical UAT instructions below apply only after explicit reactivation.

<a id="section-2"></a>

## Disposable QA data

- For auditing and QA, use fresh temporary Admin/SalesRep identities and synthetic business data in the approved main/UAT targets, then remove and verify every run-owned record. Follow the backend `scripts/qa-fixtures.py` operator and its disposable-QA runbook; retain the current task authorization, fresh run ID, private ownership journal, bounded watcher and post-commit cleanup proof. Never reuse customer accounts, change shared records/settings/stock, store credentials in logs/Git/screenshots, disable constraints, or close QA before cleanup and credential rejection evidence. This is the user-authorized default for future auditing/QA; preserve each task's environment and external-effect scope.
- Stop only the run-owned UAT/client processes, preserve main capacity and unrelated sessions, remove only temporary UAT allowlist IDs, and retain recovery state until complete. Access-token expiry is separate from refresh/session revocation and row deletion. External signature/email/file effects require an exact cleanup adapter; mocks/exports do not replace shipping-client transport and persistence proof.
- The approved disposable-QA maintenance exception permits the backend `scripts/qa_signature_objects.py` coordinator under the shared PostgreSQL maintenance lock to register/run its bounded `pharmnote-prototype-qa-signature-{main,uat}` tasks. Use only the reviewed, scanned, immutable deployed main image, existing environment runtime/execution roles, generation-specific credentials and EFS access point; UAT must be verified stopped and main stable. Require private launch intent, exact task identity, owned Visit row fences, authenticated file hashes, post-commit absence and task termination. Do not widen IAM, enable ECS Exec, change application services, cross-mount main/UAT, or create signature fixtures before the adapter is deployed and preflighted. UAT clone/start/stop/migration remains on the trusted protected workflow. Follow `docs/operations/disposable-qa/README.md`.

<a id="section-3"></a>

## Shared main/UAT task mode

- When `uat_shared_task_enabled` is true, run both backends inside the existing main Fargate task at the approved 512 CPU units/2048 MiB with one public IP. Keep standalone `backend-uat` at zero and do not run session start/stop, clone, promotion or rollback against a shared runtime. This explicit mode supersedes the separate-task/on-demand IAM and stop-schedule rules below; those remain required for legacy mode.
- Shared mode intentionally shares task IAM, network and restart fate. Preserve separate process environments, fixed database roles, JWT issuers/keys, generation tester admission and per-container EFS mounts. UAT receives no main credentials or SMTP configuration; never claim independent task-IAM isolation in shared mode.
- Keep the ingress registry on backend:8080, served by the in-task gateway; main/UAT JVMs bind loopback 8081/8082. Both API Gateway integrations must overwrite `X-Pharmnote-Runtime`; reject unknown/missing selectors and never fall back from UAT to main. These are task-internal ports, never new host bindings.
- The public gateway image has no `VOLUME` ownership metadata. Require a successful `gateway-init` container to set its private scratch volume to 101:101/0700 before gateway startup; rehearse Fargate's initial root-owned 0755 volume. Keep the initializer within the existing task limit and give it no application secrets or persistent mounts.
- Disable ECS Availability Zone rebalancing in shared mode: AWS rejects `maximumPercent=100` while rebalancing is enabled. Preserve the legacy enabled setting outside shared mode and never increase task count or deployment overlap to work around this constraint.
- Shared JVM health checks require a 300-second start period and six 30-second retries; measured concurrent cold startup exceeded the legacy grace on 0.5 vCPU. Keep the rollout's 15-minute deadline and exact-revision recovery guard. Never increase compute just to shorten cold startup.
- Hard-cap application/gateway containers and JVMs within the existing allocation; give the tunnel a 16 MiB soft reservation so its managed SSM agent can use spare task memory. The shared task limit is 2048 MiB; main/UAT hard limits are 960/896 MiB and heap caps stay 224/128 MiB to reserve native-memory headroom. Current main-only tasks use 2048 MiB; the historical 1024 MiB revision is emergency recovery only. Retain one-task deployments with zero minimum healthy percentage because the owner accepts shared outages instead of additional capacity. Apply the shared template first, deploy its exact scanned images through trusted-main `deploy-shared-uat.yml`, verify every application container healthy, and only then enable shared UAT routing. Keep the control journal in `shared` state while any UAT sidecar is active; maintenance must not treat a stopped legacy service as stopped UAT.

<a id="section-4"></a>

## Platform boundaries

- Treat `docs/architecture/uat-environment/README.md` as the UAT design contract; use the dated `docs/implementations/uat-platform/README.md` evidence for deployment claims. UAT must reuse the existing RDS endpoint/5432 and use a separate logical database and restricted identities; never create another RDS or renumber the instance to implement database isolation.
- Keep proposed UAT compute independently deployable and on demand, with a verified bounded stop before start. Account for metered task/IPv4, storage, transfer, and request usage; never describe a subdomain or shared RDS as a guarantee of a zero-cost environment. Do not add standing capacity, secrets/key fees, or change registered local ports implicitly.
- A UAT clone must preserve and verify the full logical baseline and referenced signature contents before traffic, while isolating runtime roles, token admission, outbound effects, and file access. Keep refresh and promotion explicit and main strictly outside restore/cleanup targets. Separate TestFlight delivery must not invoke the main App Review/public-release workflow. Implementing this proposal requires the corresponding application contracts, repository rules, bilingual topology, and bilingual cost ledger updates.

- Keep this repository limited to the PharmNote prototype deployment platform. Application code belongs in the backend, frontend, and mobile repositories.
- Use AWS Amplify Hosting for the static web build, API Gateway HTTPS through a VPC Link and AWS Cloud Map service discovery to ECS Fargate for the API, RDS PostgreSQL for relational data, ECR for images, and EFS for persisted private signature data. Do not add an ALB for the single prototype service.
- Configure Amplify's SPA fallback as a `200` rewrite from extensionless client routes to `/index.html`, excluding static asset extensions. Never use a `404` or `404-200` fallback for React Router paths because direct navigation must return HTTP 200.
- Use Expo EAS for native mobile builds, over-the-air updates, and store submission; mobile delivery configuration remains in the mobile repository.
- Keep the prototype in `ap-northeast-2` by default and deliberately cost-minimal. ECS tasks may use public subnets and public IPs to avoid a NAT gateway, while API Gateway is the public API boundary and security groups keep the VPC Link, application, and database access narrow.
- Keep the VPC Link, RDS, and EFS in isolated private subnets. Keep RDS non-public; only the ECS task security group may reach PostgreSQL.
- Route local PostgreSQL access only through the ECS Exec and Systems Manager tunnel in `scripts/rds-tunnel.sh`, targeting the writable `rds-tunnel` sidecar. Keep the backend root filesystem read-only; keep the sidecar non-essential, digest-pinned, and free of application secrets and persistent mounts. Never add a bastion host, public RDS endpoint, database ingress CIDR, SSH key, or alternate unregistered local port for routine operator access.
- Provision human RDS tunnel operators as persistent, dedicated Terraform-managed IAM users in the tunnel operator group. Their tunnel authorization remains available until an operator is deliberately removed from Terraform. Use renewable browser-based `aws login` session credentials through `SignInLocalDevelopmentAccess`, require MFA for every discovery, secret, and session action, and never create access keys. Do not grant tunnel operators `ecs:UpdateService`, `ecs:ExecuteCommand`, infrastructure apply, or deployment permissions.
- Let ECS manage Cloud Map task registration and deregistration. Do not add an empty `health_check_custom_config` block: AWS omits it on read and Terraform then proposes a destructive Cloud Map replacement on every subsequent plan.
- Treat `pharm-note.com` as the prototype's configured root domain: publish the Amplify web app at the zone apex and `dapharm.pharm-note.com`, and publish the Regional API Gateway endpoint at `api.pharm-note.com`. The Dapharm hostname is a public alias for the frontend's existing internal `demo` workspace, not a backend tenant rename. Register and renew the root domain through Route 53 Domains, but keep the non-refundable registration purchase and registrant contact data outside Terraform. Reuse the hosted zone that Route 53 creates automatically instead of creating a duplicate zone.
- Retain an explicit empty-`domain_name` fallback that creates no public Route 53 or ACM resources and uses the managed Amplify/API Gateway endpoints. During custom-domain cutover, keep the managed Amplify URL, `https://pharm-note.com`, and `https://dapharm.pharm-note.com` in API Gateway and backend CORS until a reviewed change deliberately retires an origin.
- When the custom domain is enabled, provision the invitation sender as an SES domain identity with 2048-bit Easy DKIM, a `bounce.<domain>` custom MAIL FROM domain whose MX-failure behavior rejects the message, SPF, and monitoring-mode DMARC. Default to SES invitations from `invite@<domain>` and direct activation links to the company hostname when it is configured. The empty-domain fallback must create no SES, mail DNS, or SES task-role policy and must inject no invitation email configuration into ECS.

- Keep SMTP invitation delivery opt-in and authenticated with verified TLS: `starttls`/587 or `implicit`/465. Preserve SES defaults, the empty-domain fail-closed path and unconfigured UAT. Inject SMTP username/password only through the two exact operator-created Standard SecureString references under `/pharmnote-prototype/main/invitation-smtp/`; grant only the main execution role `ssm:GetParameters` on those ARNs. Never create/read those values with Terraform, place them under the UAT-readable `/main/runtime/` namespace, or grant UAT SMTP credentials/egress.
- Follow `docs/operations/invitation-smtp/README.md` for cutover. Keep `invitation_ses_send_enabled=true` while registering SMTP configuration and deploying the reviewed backend image; Terraform ignores the service task definition and does not adopt a new revision. Require the backend deployment to render its immutable image into the verified latest family revision; never deploy the Terraform `:bootstrap` template directly. Retire the exact SES grant only after SMTP rollout and delivery acceptance; restore it before any SES rollback. Keep protected plan/apply inputs aligned and secrets outside plans/logs/Git.

<a id="section-5"></a>

## The `<notion-task>` Command

- Treat a user message that starts with `<notion-task>` followed by one or more QA identifiers, for example `<notion-task> QA-20` or `<notion-task> QA-20 and QA-21`, as an end-to-end implementation, merge, and release request for exactly those tracker issues. Do not trigger this workflow when the token appears later in ordinary prose.
- The command itself authorizes source discovery, scoped implementation, tests, runtime proof, documentation, commit, push, PRs, required-check monitoring, guarded merges, and final-batch TestFlight, UAT, and production delivery through existing protected workflows, including the canonical main App Review/automatic-release path. Wait until every named job and task is complete and every in-scope PR is merged before manual release dispatch. It does not authorize unrelated PRs, force merges, credential changes, purchases, implicit UAT clone/refresh, production-data mutation outside approved synthetic/test cleanup, or unsupported completion claims.
- Fetch each named live tracker page and all current/approved linked Notion specifications, attachments, UAT rows, and final named Claude Design or governing HTML files before coding. Record stable page/project/file identifiers, current modification evidence, and any unavailable source. Notion governs behavior, data, permissions, and acceptance; the final named design governs presentation and interaction.
- Treat every QA identifier as a solid, independent task with its own requirement-to-evidence ledger and final tracker update. Build a coverage matrix for every affected screen, state, interaction, API operation, authorization boundary, persistence effect, test, viewport, and runtime. Split cross-repository and cross-layer work into correctly based PR stacks before editing.
- Reproduce the reported failure first and trace it through rendered UI, the exact shipping-client request, backend handling, and committed database or ledger effects. A mock, browser request, export, screenshot, build, or passing unit test is never a substitute for the missing evidence class.
- For mobile visual proof, use the local iOS Simulator and/or Android emulator by default and label every artifact as emulator/simulator evidence. Never describe it as physical-device or TestFlight proof. If the approved acceptance row specifically requires a physical device, preserve that row as unavailable unless the user explicitly waives it; record the waiver without converting it into a pass.
- Before merging, re-fetch the named tracker pages, re-audit the source inventory against the final diff, require every coverage row to be `Verified` or explicitly waived, and wait for all required PR checks. Merge with full-SHA head guards in dependency order, preserve reviewable commit history, synchronize final `main`, and verify automatic final-main CI/deployment states when the command's acceptance scope requires them.
- Update each tracker issue to `완료` / `통과` only after its implementation and required evidence are complete. Append exact tests, runtime targets, screenshots, request/correlation IDs, server effects, PRs, merge SHAs, and deployment provenance. Report implementation, CI, merge, deployment, emulator proof, native build, TestFlight/App Store state, and public availability as separate facts.

- After the final cross-repository merge barrier, release and verify production API/web/OTA, UAT API/web, main TestFlight, and separate UAT TestFlight; use the main canonical release once for App Review and automatic production release after Apple approval. Monitor real outcomes, record exact final-main/artifact/build provenance and pending/failed stages, and follow `docs/architecture/notion-task-release/README.md`. This command authorizes CI/deployment/store monitoring and supersedes invocation-only stopping rules for this batch; never report a pending Apple review as public availability.

<a id="section-7"></a>

## Terraform rules

- Treat the current Notion tracker verdict and every linked UAT row as acceptance evidence for cross-repository QA work. `신규`, `반려`, `재테스트`, `부분통과`, `실패`, or an unchecked live-platform row blocks a delivered claim.
- Keep committed Terraform, format/validate/test, reviewed remote-state plan, apply, resource readiness, deployed application configuration, public DNS/CORS behavior, provider delivery, and recipient confirmation as separate evidence. Never infer a later stage from an earlier stage.
- For CORS defects, capture the exact production Origin, method, requested headers, returned allow headers, status, correlation/request ID, and whether the application mutation was sent. A minimal preflight or direct API request does not prove the real browser header set.
- For invitation email, require live provider configuration, ECS invitation values, least-privilege credential/send access, one approved recipient delivery, activation, retry/failure behavior, and redaction evidence before calling the QA externally complete. The SES path additionally requires identity/DKIM/MAIL FROM and deployed task-role proof; the SMTP path requires TLS/authentication and deployed execution-role secret-reference proof. Provider acceptance alone never proves inbox receipt.
- Diagnose invitation failures from the exact persisted delivery error plus current SES account/identity state and deployed task-role policy; do not infer arbitrary-recipient support from a successful verified-mailbox test. Follow `docs/operations/invitation-delivery/README.md`; production-access submission, recipient verification mail, IAM/apply changes and real sends require their own explicit authorization.

- Bootstrap state storage and GitHub OIDC separately from the main prototype environment. Reuse the account-wide `token.actions.githubusercontent.com` OIDC provider when it already exists; never try to create a duplicate provider in the same AWS account.
- Store environment state in a versioned, encrypted S3 bucket and use the S3 backend lockfile. Do not add DynamoDB state locking.
- Pin Terraform and provider version constraints. Commit `.terraform.lock.hcl` files.
- Never commit state, plans, credentials, generated secrets, or `.tfvars` containing secrets.
- Treat `terraform apply` as an explicit operator action. Pull requests may format, initialize without a backend, validate, lint, and run security checks. The apply workflow must require a typed confirmation and a protected GitHub environment.
- Treat any unexpected replacement in a live plan as a blocker. Resolve provider round-trip drift before applying, especially when the replaced resource feeds API Gateway or ECS identifiers.
- Use GitHub Actions OIDC for AWS access. Trust both GitHub's legacy name-based subject and its immutable owner/repository-ID subject, using exact IDs with no wildcard. Reverify numeric IDs with the GitHub API when a repository or owner changes. Do not create or document long-lived AWS access keys.
- Keep the GitHub Terraform role's human-operator IAM management limited to the exact prototype tunnel group and the dedicated operator user path/name prefix. Include the group policy, managed-policy attachment, membership, and user lifecycle actions required by Terraform, but never grant access-key creation or account-wide user/group management.
- Export stable outputs needed by application deployment workflows; do not duplicate generated AWS identifiers in application source.
- Keep the backend deployment role repository-scoped while allowing the exact ECR read, upload, manifest publication, image description, and scan actions required by Docker Buildx and digest-pinned deployment. In particular, retain `ecr:BatchGetImage`; Buildx reads the published manifest during push finalization.
- Grant the ECS task role only `ses:SendEmail` against the exact Terraform-managed invitation domain identity and, while SES remains sandboxed, the exact verified-recipient identity ARNs configured through `INVITATION_SANDBOX_RECIPIENT_ADDRESSES`. Constrain the policy with the exact `ses:FromAddress` and allowlisted `ses:Recipients`; never replace these resources or conditions with account-wide access. Remove the recipient list only after live SES reports production access and a reviewed plan proves the sandbox identities disappear.
- For same-account SES delivery, inject the verified sender address but not `INVITATION_FROM_IDENTITY_ARN`: `FromEmailAddressIdentityArn` is delegation-only and requires an explicitly approved cross-account sending-authorization policy. Preserve the exact-identity task-role resources and never replace them with `Resource = "*"`. While SES is sandboxed, runtime sign-off requires both the AWS mailbox simulator and a verified real recipient; simulator success alone is insufficient. Prove the real recipient with the deployed task role, not a broader operator identity.
- Keep the frontend deployment role limited to Amplify `CreateDeployment`, `StartDeployment`, and `GetJob` on the app, the `main` branch, and that branch's `deployments/*` and `jobs/*` resources. Do not replace these exact resources with account-wide Amplify access.
- Keep mock Terraform tests for the configured `pharm-note.com` apex, the `dapharm.pharm-note.com` company hostname, its optional empty-label fallback, the explicit no-domain fallback, and existing-hosted-zone reuse, and validate every workflow with actionlint in CI.
- Run every infrastructure GitHub Actions job on the repository-scoped `[self-hosted, macOS, ARM64, pharmnote-infrastructure]` runner. Keep `.github/actionlint.yaml` synchronized with the custom label, verify the runner is online before merging workflow changes, and never fall back to a GitHub-hosted label to bypass an unavailable runner.

<a id="section-8"></a>

## Prototype application assumptions

- Start the ECS service at desired count zero so the first Terraform apply does not require a pre-existing image. The backend deployment workflow publishes the first image and raises desired count to one.
- Use Liquibase `dev` contexts only for this prototype so the approved demonstration accounts and sample data exist. This must not become a production default.
- Enable the backend tenant header for the prototype. The public `dapharm.pharm-note.com` hostname resolves to the internal `demo` workspace in the frontend, while native mobile and compatibility clients continue to send that workspace key explicitly.
- Keep API Gateway and backend CORS aligned for `Authorization`, `Content-Type`, `Idempotency-Key`, `If-Match`, `X-Correlation-Id`, and `X-Tenant-Subdomain`; expose `X-Correlation-Id`. Conditional-write clients must be able to send `If-Match` through both layers.
- Enable `AUTH_PROTOTYPE_ADMIN_SHORTCUT_ENABLED` only in the prototype and isolated UAT task definitions. UAT must additionally admit the configured administrator through its explicit tester UUID allowlist. It exposes a passwordless demonstration-admin session only through the backend's fixed tenant/user, exact CORS origin, rate limit, and security-audit controls; never copy the flag into a production environment.
- Persist `/var/lib/pharmnote/private-data` on EFS. Do not place private signature content in the container layer or a public object store.

<a id="section-9"></a>

## Architecture documentation

- Treat `docs/architecture/infrastructure-topology/README.md` and `README.ko.md` as one bilingual topology contract. Keep every Mermaid node, edge, label, inventory row, and stated omission synchronized.
- Update both topology documents in the same change whenever a resource, region, trust relationship, network or security-group path, port, data flow, persistence boundary, deployment target, runtime ownership rule, or public-domain path changes.
- Derive diagrams from committed Terraform and workflows. Distinguish always-created, conditional, runtime-owned, external, and explicitly absent components; do not add inferred services merely to make a diagram look complete.
- Keep complex views split by concern and validate Mermaid syntax and relative source links before publishing.

<a id="section-10"></a>

## Cost governance

- Treat `docs/operations/infrastructure-costs/README.md` and `README.ko.md` as one bilingual cost ledger. Keep their assumptions, unit prices, formulas, scenario totals, and change history synchronized.
- Update both ledgers in the same change whenever Terraform or deployment behavior changes a billable resource, region, capacity, retention period, runtime task count, domain, certificate mode, backup, storage class, log volume, or data path.
- Refresh affected rates from the AWS Price List API or an official AWS pricing page, date the evidence, distinguish configured estimates from observed runtime and invoiced cost, and append a history row instead of rewriting prior history.
- Inspect runtime-owned ECS desired/running count and RDS autoscaled storage after apply even when Terraform ignores or does not propose those values. Reconcile closed billing periods through Cost Explorer or CUR without committing account-wide billing exports.

<a id="section-11"></a>

## Required validation

Before publishing infrastructure changes, run:

```bash
terraform fmt -check -recursive
terraform -chdir=bootstrap init -backend=false
terraform -chdir=bootstrap validate
terraform -chdir=bootstrap test
terraform -chdir=environments/prototype init -backend=false
terraform -chdir=environments/prototype validate
terraform -chdir=environments/prototype test
bash -n scripts/rds-tunnel.sh
./scripts/rds-tunnel.sh --help
scripts/tests/rds-tunnel.sh
```

Run `shellcheck scripts/rds-tunnel.sh`, the repository lint and security workflow, and `./scripts/rds-tunnel.sh check` against the intended AWS profile when available. The live check is read-only but requires an applied ECS Exec configuration. Record any check that cannot run rather than presenting it as passed.

<a id="section-12"></a>

## CI scheduling

- Run automatic CI only for pushes to `main`; do not add pull-request or task-branch triggers. Skip changes limited to Markdown or `docs/`. Keep manual dispatch for deliberate diagnosis.
- Use proportionate local validation before merging. Missing PR CI is expected under this policy; do not repeatedly dispatch checks while assembling or integrating a stack. After the final main merge, inspect its CI and fix any failure immediately on a scoped follow-up branch. Preserve SHA-guarded merge commits and the immediate-parent stack order.
- Automatic application delivery inherits the CI documentation-only exclusions through successful main-push CI completion. Manual release, store submission and Terraform operations retain their separate triggers and authorization boundaries.

- Use a repository-scoped persistent Terraform provider cache under the runner tool cache; create it before initialization and use `-lockfile=readonly` in CI. Never cache Terraform state, plans, credentials or the working `.terraform` directories.

- Keep Terraform plan and typed-confirmation apply dispatches on trusted main. Reuse the repository provider download cache with read-only lockfiles; retain protected environments, OIDC, state locking and exact saved-plan apply.
- Do not work around a runner setup/authentication failure by granting broader credentials, changing runner labels, or blindly retrying an apply.

<a id="section-13"></a>

## UAT infrastructure boundary

- Keep UAT opt-in (`uat_enabled`) and its ECS desired count zero in Terraform. Reuse the one RDS host on 5432, existing VPC Link, Amplify app, private namespace and EFS filesystem; use a separate API, service, generation access point, protected `uat` deployment roles and Standard SSM parameters. Secret values belong outside Terraform. Never grant the UAT task production secret, file, SES or database access.
- Enable `main_runtime_enforced` only after dedicated main runtime credentials exist and migrations have an explicit operator/job path. Enforced main and UAT app containers never receive database owner credentials; automatic in-process Liquibase is disabled. UAT deployment must establish and verify its durable stop schedule before starting compute.
- Keep retained clone access points explicit until coordinated rollback retention expires. Adding UAT expands the existing web certificate SAN set with create-before-destroy; this is the only expected existing certificate replacement and must preserve all main DNS names. Review the exact live plan before apply.
- Run UAT lifecycle data/compute operations only through trusted-main `uat-operations.yml` in `prototype-apply`, sharing Terraform workflow concurrency and PostgreSQL maintenance lock `736182946210` in `postgres` with the backend migration job. The narrowly scoped synthetic identity/row/signature maintenance exception is governed by Disposable QA data above and its runbook; it never changes service capacity or clone state. Bootstrap resources before role enforcement, but require a stable, actually deployed restricted main runtime before UAT startup. Check shared-RDS capacity thresholds only before cloning; normal UAT startup must not depend on resource thresholds or CloudWatch metric availability. Preserve generation/isolation checks, scanned image verification, the two-connection pool, verified stop schedule and readiness rollback; never resize capacity automatically.
- Keep the one-off operator and main migration separate from application tasks, with 15-minute and 10-minute process deadlines. Verify the independent main recovery schedule before pausing main and the UAT stop schedule before starting UAT. Clone into a new named candidate, hash every schema/table/chunk and decrypted file against the same fenced snapshot, verify again before atomic promotion, retain old generations for coordinated rollback, and never copy UAT changes back into main.
- Store operator images in their separate five-version immutable ECR repository so maintenance artifacts cannot evict backend rollback images. Enforce the EFS resource-policy denies as well as task IAM: main/UAT may mount only their own access point, and the operator may read main but write only its candidate. The backend UAT role publishes images only; infrastructure owns service and schedule mutations. Keep secret values and copied rows out of Terraform, logs, Git and CI artifacts.
- Validate both disabled and enabled UAT Terraform plans, scan enabled declarations with `scripts/uat/tests/security.tfvars`, and run operator failure tests plus the no-host-port PostgreSQL clone rehearsal before publishing lifecycle changes. The synthetic operator owner must have CREATEDB/CREATEROLE without superuser or BYPASSRLS. Preserve the two-connection UAT pool and bounded query/lock/idle-transaction timeouts.

- Authenticate unattended UAT operator image operations with masked, job-scoped ECR auth in a private temporary Docker config and always remove it. Do not use `docker login`, which can invoke the interactive macOS Keychain helper on the self-hosted runner.

- Configure the pinned Docker Buildx action after setting the isolated Docker config, and build operator images explicitly for `linux/amd64` with `--load` before local scanning. Never fall back to the legacy Docker builder on the ARM64 runner.

- Refresh the operator Dockerfile's named `runtime` stage on every new CI/release image build with `--no-cache-filter runtime`; `apk upgrade --no-cache` alone does not invalidate Docker's cached layers. Keep the base digest pinned, require Python3 at least3.12.15-r0 and libexpat at least2.8.5-r0, and scan the exact rebuilt image before publication. Reused immutable release digests must still pass a current scan; never overwrite or waive a vulnerable image.

- Declare the operator's `/tmp` volume in its Dockerfile with UID/GID 10002 ownership and mode 0700 so ECS initializes the matching ephemeral mount for the non-root user. Rehearse with a read-only root and the image-declared volume; a permissive local tmpfs override hides Fargate permission failures.

- After ECS reports main stopped, wait at most 60 seconds for every other source client to disconnect while holding the source write fence. ECS running counts can reach zero before graceful task shutdown closes its pool. Never ignore or terminate remaining clients; fail closed at the drain deadline.

- Schema hashing may normalize only PostgreSQL's equivalent placement of the lossless cast from a literal unbounded-varchar array to text array. Preserve literal values/order, bounded casts, all other SQL, strings and function bodies; never ignore constraint or index differences broadly. Include real dump/restore coverage and negative canonicalization tests.

- Bind Spring Boot Hikari settings using canonical environment names: `SPRING_DATASOURCE_HIKARI_MAXIMUMPOOLSIZE`, `MINIMUMIDLE`, `CONNECTIONTIMEOUT`, and `CONNECTIONINITSQL` (with the same prefix). Do not insert underscores inside a property name; verify the exact task environment against a real restricted-role application startup and PostgreSQL session settings.

<a id="section-14"></a>

## Temporary Docker build cleanup

- Keep `docker/setup-buildx-action` cleanup enabled. Remove only the job-scoped registry auth file in an `always()` step; preserve `DOCKER_CONFIG` builder metadata until the action post cleanup removes its temporary builder. Verify task-owned containers are gone after success, failure or cancellation; reconcile interrupted leftovers only after excluding active builds, and never use global Docker prune.

- Serialize disposable fixture prepare/track/cleanup commands with trusted UAT start/stop/migration operations; they share the PostgreSQL maintenance lock. Wait for the exact workflow outcome before another fixture DB command. Reconcile acknowledged lock refusals and clone capacity refusals without reseeding or widening guards; preserve the same journal until cleanup, observed credential rejection after conservative access expiry, and watcher exit are verified.

- UAT may enable the fixed `demo`/`admin` prototype shortcut only with a compatible backend that checks the configured administrator UUID against the explicit generation tester allowlist. Never auto-allowlist a user or expose a password in client artifacts; preserve origin checks, audit, lockout, rate limits and the verified stop schedule.
