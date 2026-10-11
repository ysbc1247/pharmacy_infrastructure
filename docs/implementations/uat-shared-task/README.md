# Main and UAT in the existing Fargate task

**Superseded on 2026-10-11:** the owner permanently retired UAT. Current implementation and deployment evidence are in [UAT retirement](../../implementations/uat-retirement/README.md). Main alone retains 0.5 vCPU / 2 GiB; the earlier shared-mode sections below are historical and must not authorize a restart.

Decision: 2026-10-10, amended 2026-10-11, Asia/Seoul. The owner requested permanent UAT availability and accepted shared restart behavior, then explicitly approved increasing memory to 2 GiB after a UAT out-of-memory failure. CPU, task count and public IPv4 count stay fixed. Source configuration is distinct from the dated live rollout evidence below.

## Cause and design

The standalone UAT service automatically stopped after its 60-minute session at 2026-10-10 01:46:46 KST. At investigation, `backend-uat` had desired/running/pending counts 0/0/0, while API Gateway returned its bare HTTP 500 and the web client advised checking testing hours. The expired control journal still said `running`; that journal was not proof of live compute. Another temporary start would reproduce the same outage at the next deadline.

`uat_shared_task_enabled` puts `backend`, `uat-backend`, `gateway` and `rds-tunnel` in the existing `pharmnote-prototype-backend` task. CPU remains **512 units**, memory **2048 MiB**, running service count **one** and public IPv4 count **one**. The standalone UAT service stays stopped. Both applications use the same currently reviewed image initially; main deployment may later change only its own image, retaining the separately pinned UAT digest.

| Container | Memory limit / reservation | Java heap cap | Listener / purpose |
| --- | ---: | ---: | --- |
| backend | 960 MiB | 224 MiB | 127.0.0.1:8081, main |
| uat-backend | 896 MiB | 128 MiB | 127.0.0.1:8082, UAT |
| gateway | 32 MiB | — | 8080, existing registered ingress |
| rds-tunnel | 16 MiB soft reservation | — | existing operator tunnel |
| gateway-init | 16 MiB, exits before gateway startup | — | initialize private scratch ownership |

The tunnel retains burst access to unused task memory for its managed SSM agent; all containers remain subject to the approved 2048 MiB task limit. A read-only session on the existing task measured about 36 MiB for the base SSM agent/worker, plus about 19 MiB per session worker, so a 16 MiB hard limit would break operator access. Application and gateway limits remain hard caps.

Fargate initializes empty bind volumes as root-owned 0755 unless the image declares matching `VOLUME` metadata. The pinned public gateway image has none. A 16 MiB non-essential initializer, reusing the existing tunnel image, changes only the gateway scratch volume to UID/GID 101 and mode 0700, then exits. Gateway startup depends on its successful completion. The integration rehearsal starts with root-owned 0755 storage to verify this exact boundary. See [AWS bind-mount ownership](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/bind-mounts.html).

The main/UAT hard limits total 1856 MiB, leaving 192 MiB for the gateway, initializer, tunnel and task headroom. Declared container hard limits plus the tunnel reservation total 1920 MiB. Keep the existing 224/128 MiB heap caps: the capacity increase supplies native-memory headroom instead of immediately consuming the extra allocation with larger heaps.

The two JVMs use Serial GC, capped metaspace/code cache and smaller thread pools. Automatic migrations stay disabled. Application startup, heap pressure and failure recovery must be verified on the deployed task; these small allocations are appropriate for the explicitly accepted low-stability prototype, not a production availability guarantee.

The first live shared task used a 180-second start period and three retries. ECS stopped it for failed health checks just before main completed startup in 268.88 seconds; neither application logged an out-of-memory failure, and observed task memory reached about 80% during startup. Restore the prior exact main revision before retrying. Both application checks now allow a 300-second start period and six retries at 30 seconds, within the 15-minute rollout deadline. Cold replacement can interrupt both APIs for several minutes with this unchanged half-vCPU allocation.

ECS supports one service registry per service. Retain the existing ECS-managed `backend:8080` registration, but let nginx own that socket in the shared `awsvpc` network namespace. Both API Gateway integrations overwrite `X-Pharmnote-Runtime` with their fixed environment. The gateway selects only loopback 8081 or 8082, strips that header upstream, rejects absent/unknown selectors and never retries UAT against main. The internal listener ports create no host-port bindings. See [ECS service registries](https://docs.aws.amazon.com/AmazonECS/latest/APIReference/API_ServiceRegistry.html).

## Isolation and accepted tradeoffs

Each process retains a fixed database URL/restricted role, its own JWT issuer/key, separate secret injection and separate EFS mount/access point. The UAT allowlist/authentication cutoff, disabled invitation provider, two-connection pool and query timeouts remain intact. SMTP credentials are injected only into main. The gateway receives no application secrets and writes temporary files only under its own `/tmp` volume.

Task IAM, network and restart fate are now **shared**. The execution role can inject both sets of credentials, and the task role can mount the two exact access points. This explicitly replaces independent task-IAM separation; it must not be described as a hard security boundary between hostile containers. Application/database isolation is retained. A crash of either essential backend causes ECS to replace the task, affecting both services. Deployment minimum/maximum healthy percentages are 0/100, avoiding a second task during rollout at the cost of an outage.

Rejected alternatives: an always-running second task adds recurring compute/IPv4 usage; repeated one-hour restarts do not resolve availability; a wake-on-demand control plane adds complexity and still meters runtime. The chosen approach reuses the existing allocation and the owner accepted its shared failure domain.

Shared mode disables ECS Availability Zone rebalancing. AWS rejects a deployment maximum of 100% while rebalancing is enabled; the first apply registered the shared templates and scoped policies but left the main service unchanged for this reason. The correction preserves one-task capacity instead of increasing the deployment maximum. Legacy mode retains rebalancing.

## Rollout

Use trusted main and the protected `prototype-apply` environment. Inspect all active backend/infrastructure deployments before starting; do not overlap a backend rollout. Preserve an exact prior task-definition ARN for recovery. The user request authorizes this rollout; no database refresh or copied business-data changes are included.

1. Verify the active generation manifest and both immutable image scans. Keep the standalone service at zero. Set protected variables `UAT_SHARED_TASK_ENABLED=true`, `UAT_SHARED_ROUTING_ENABLED=false`, and `UAT_SHARED_IMAGE_DIGEST` to the reviewed digest. Retain existing UAT/main/SMTP inputs.
2. Run `plan.yml`. Review the exact plan: no new RDS, service, load balancer, NAT, paid key/secret, capacity increase or unexpected replacement. Expected changes are task templates, exact IAM/EFS permissions, deployment percentages and fixed API header mapping. Run typed-confirmation `apply.yml` with `confirmation=APPLY`. Terraform registers templates but does not adopt a task-definition revision.
3. Run `deploy-shared-uat.yml`. Its renderer preserves the currently deployed main image, verifies both scans and the active UAT generation, records `state=shared` before launch, and deploys one task. Require exact-revision ECS stability, healthy main/UAT/gateway containers and main public readiness. Failed rollout requests the previous task and retains a fail-closed maintenance journal until recovery is observed.
4. Set `UAT_SHARED_ROUTING_ENABLED=true`. Review and apply the routing-only plan. Verify public main and UAT readiness, UAT login behavior, CORS, independent JWT admission, the exact active task and the stopped standalone service.
5. Deploy the frontend UAT release from merged main. It keeps the same API URL and replaces operating-hours copy with temporary-failure/retry guidance. Static web identity and live API readiness are separate checks.

```bash
gh workflow run plan.yml --repo ysbc1247/pharmacy_infrastructure --ref main
gh workflow run apply.yml --repo ysbc1247/pharmacy_infrastructure --ref main -f confirmation=APPLY
gh workflow run deploy-shared-uat.yml --repo ysbc1247/pharmacy_infrastructure --ref main
curl --fail https://api.pharm-note.com/actuator/health/readiness
curl --fail https://uat-api.pharm-note.com/actuator/health/readiness
```

## Maintenance and recovery

`uat-operations.yml` refuses legacy start/stop/clone/promote/rollback while its applied template says shared mode is enabled. `state=shared` also fails the backend migration runner's existing stopped-generation check. Never infer stopped UAT from the standalone service count; the live UAT process is inside main.

To return to standalone operation, first disable shared UAT routing, retain the prior main image and shared-task ARN, disable shared-task configuration through a reviewed plan/apply, then deploy the resulting main-only template. Verify main readiness and absence of all old shared tasks/UAT DB sessions before marking the generation stopped or invoking legacy maintenance. Re-enabling UAT as a separate running task incurs additional runtime charges and needs explicit authorization. Do not clone or migrate an active sidecar.

For a failed shared rollout, the rollout script requests the previous exact task definition and verifies recovery before restoring the prior control journal. If the process is interrupted or recovery cannot be verified, the shared journal remains intentionally blocking; inspect the actual service before recovery. Old one-time stop schedules target only `backend-uat` and cannot shut down main; never retarget those schedules to main.

## Verification

Use `python -m unittest discover -s scripts/uat/tests -p 'test_*.py'`, Terraform disabled/enabled/shared mock plans, and `python scripts/uat/tests/check_shared_gateway.py`. The latter starts temporary Docker containers without host ports, verifies query/body/auth forwarding and routing failure behavior, and removes its own containers/volumes in `finally`. Keep pinned gateway and operator image scans clean. Run the existing PostgreSQL clone rehearsal and repository validation before publishing lifecycle changes.

Local and deployed results must be dated separately. A successful configuration test is not proof of live UAT availability or a guarantee that a small shared JVM will never exhaust memory. No physical-device, TestFlight, business-flow or billing-invoice acceptance is implied by this infrastructure change.

### Local observations — 2026-10-10

- Operator unit suite: 26 passed. Prototype Terraform mock plans: 23 passed; bootstrap: 2 passed. Formatting/validation, actionlint, TFLint, shell syntax/ShellCheck and RDS tunnel regression checks passed. Enabled-UAT configuration scan reported zero HIGH/CRITICAL findings. The first shared Terraform fixture lacked computed Cloud Map/task identifiers; explicit mock identifiers corrected it without changing assertions.
- Real pinned nginx gateway: environment routing, query string, binary POST body, authorization/content-type forwarding, missing/unknown selector rejection and no UAT-to-main fallback passed. The first read-only run exposed default fastcgi/uwsgi/scgi temp directories; every nginx temp path now targets its private writable volume. The pinned slim image scan reported zero HIGH/CRITICAL findings.
- Exact deployed backend JAR from digest `sha256:b27b85181fb788d894c73f615c20c18e6ef5225ffb3343cfac9c6af0cfd94d95` started twice under the proposed hard caps in a native ARM Linux Java 25 runtime: main approximately 501.2 MiB/560 MiB, UAT 351.5–351.7 MiB/400 MiB, both readiness UP. This used separate synthetic empty databases and disabled in-process migrations, so it proves startup/memory behavior only, not business acceptance or x86 Fargate runtime behavior. An earlier amd64-emulated attempt incorrectly ran migrations inside UAT and was OOM-killed at 400 MiB. All task-owned test containers were removed; the existing local PostgreSQL service was preserved.
- Frontend focused login/transport regressions: 8 passed. Lint had no errors and one existing unrelated CatalogHierarchyList hook dependency warning.

- Reviewed live-state plan: 3 additions, 6 updates, 2 removals. Both replacements are expected task-definition revisions (main template and operator guard); the existing main service still points to active revision 98. The only new resource is an exact-generation execution-role IAM policy. No RDS/network/storage/paid-secret/service additions or capacity changes were proposed. This is plan evidence, not apply evidence.

## Live verification — 2026-10-10 19:11 KST

The shared mode and UAT routing are applied. ECS service `backend` runs exactly one healthy task at revision `pharmnote-prototype-backend:102`, with **512 CPU units, 1024 MiB and one public IPv4 address**. The entire prototype cluster has one running task; `backend-uat` remains at desired/running/pending zero. Main, UAT and gateway health checks pass; the scratch initializer exited successfully. The SSM control journal is `state=shared`, `verified=true`, with no `stopAt`. No UAT stop schedules remain.

Both API Gateway integrations now use the existing main Cloud Map service `srv-ghjzs5olabgov44g`, with fixed overwritten environment selectors. The two database identities, injected JWT material and EFS mounts remain separate. Both applications use the preserved image `sha256:b27b85181fb788d894c73f615c20c18e6ef5225ffb3343cfac9c6af0cfd94d95`; no backend rebuild, database clone or schema migration was performed.

Successful cold-start durations were **240.915 seconds for main** and **282.017 seconds for UAT**. CloudWatch task memory settled around 85–86%, with a recorded maximum of 86.33% through 19:09 KST. This is a startup and light-smoke observation, not a load-test or availability guarantee. Shared cold restarts interrupt both APIs for several minutes. The first attempt was stopped by the shorter health deadline; the exact prior revision 98 was restored and observed publicly healthy at 18:52:32 KST before the corrected retry. The maintenance journal stayed fail-closed during recovery.

### Public checks and delivered web artifact

At 19:08:46 KST, main and UAT readiness both returned HTTP 200 with `status=UP`. UAT login preflight allowed the exact UAT web origin and the client header set (`content-type`, `authorization`, `x-tenant-subdomain`, `idempotency-key`, `if-match`). An empty login payload reached application validation and returned HTTP 400 `COMMON-001`; its correlation ID was `8a872b7f-2495-4a9c-8b46-b759c1c3d36f`. No customer account was used. Successful authenticated login, business workflows, native/TestFlight behavior and sustained-load acceptance were not exercised in this infrastructure smoke check.

The hosted UAT `release.json` reports frontend source `2c760f44c4613defb58f1f4d9349131e2632ee5f` and `https://uat-api.pharm-note.com`. The live JavaScript contains the retry guidance and no longer contains the operating-hours message. Frontend CI passed all **560 tests** after one unrelated courier test timed out on the first run; that file passed its focused 19-test rerun, and both the full CI rerun and UAT delivery's full suite passed. UAT delivery also passed 10 exact-configuration tests. The main web deployment passed.

### Protected workflow outcomes

| Workflow | Run | Result |
| --- | --- | --- |
| Infrastructure CI, final runtime source | [38042835090](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/38042835090) | Passed: 26 operator tests, 23 prototype / 2 bootstrap plans, clone recovery, gateway initialization/routing and security checks |
| Initial infrastructure apply | [38041503822](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/38041503822) | Partial; AWS rejected AZ rebalancing with maximum 100%; main stayed on revision 98 |
| Rebalancing correction apply | [38041926654](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/38041926654) | Passed |
| First shared rollout | [38042193389](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/38042193389) | Cancelled after premature health failure; exact revision 98 recovered |
| Startup-grace apply | [38042849641](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/38042849641) | Passed |
| Corrected shared rollout | [38043191625](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/38043191625) | Passed; exact revision 102 and public main readiness verified |
| UAT routing apply | [38043758197](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/38043758197) | Passed; existing integration URI only |
| Frontend CI | [38040905980](https://github.com/ysbc1247/pharmacy_frontend/actions/runs/38040905980) | Passed on retry |
| UAT web delivery | [38041112912](https://github.com/ysbc1247/pharmacy_frontend/actions/runs/38041112912) | Passed; hosted artifact identity verified |
| Main web delivery | [38041515930](https://github.com/ysbc1247/pharmacy_frontend/actions/runs/38041515930) | Passed |

### Merged changes

The original infrastructure stack merged from tip to immediate parent, then into main. Subsequent small corrections were independently reviewed and merged with full-head SHA guards. Unrelated open PRs were left untouched.

| PR | Branch → immediate base | Merged head | Merge commit |
| --- | --- | --- | --- |
| [pharmacy_infrastructure #112](https://github.com/ysbc1247/pharmacy_infrastructure/pull/112) | `docs/uat-shared-task` → `test/uat-shared-task` | `b32b2fe428aaa66458a0bc285bd4580691a31da9` | `f4378ff7b68ba8be45b077e2667b4acecf715b21` |
| [pharmacy_infrastructure #111](https://github.com/ysbc1247/pharmacy_infrastructure/pull/111) | `test/uat-shared-task` → `feat/uat-shared-task` | `f4378ff7b68ba8be45b077e2667b4acecf715b21` | `1942c1f254ffe1036a8fcec62d34b957940a9382` |
| [pharmacy_infrastructure #110](https://github.com/ysbc1247/pharmacy_infrastructure/pull/110) | `feat/uat-shared-task` → `main` | `1942c1f254ffe1036a8fcec62d34b957940a9382` | `5e4065d5dbca52ddf63f438c090af314c15e9daa` |
| [pharmacy_infrastructure #113](https://github.com/ysbc1247/pharmacy_infrastructure/pull/113) | `fix/uat-gateway-volume-init` → `main` | `80b0faa84549fb4540e4b03296002e0658fd8a32` | `e399b86a76bdbd2861378880ce34e59086f6210b` |
| [pharmacy_infrastructure #114](https://github.com/ysbc1247/pharmacy_infrastructure/pull/114) | `fix/uat-single-task-rebalancing` → `main` | `ac9b68efec5d013b1b512bdc9a6ee107c5f5bd48` | `0ff0f98bea874cd45ea2dcf13ee475fe22cc0c9c` |
| [pharmacy_infrastructure #115](https://github.com/ysbc1247/pharmacy_infrastructure/pull/115) | `fix/uat-shared-startup-grace` → `main` | `da5dcfba62062e7c5cb32b3d89b020936aa18708` | `92a6b1e0c6a953d12e4ad66bbc8213f7c36863ec` |
| [pharmacy_frontend #393](https://github.com/ysbc1247/pharmacy_frontend/pull/393) | `fix/uat-connection-message` → `main` | `25dc4886cab666bd29251d61ae38882b22b72c7c` | `2c760f44c4613defb58f1f4d9349131e2632ee5f` |
| [pharmacy_backend #457](https://github.com/ysbc1247/pharmacy_backend/pull/457) | `docs/uat-shared-runtime` → `main` | `1a81f46eee4979c91d6ac0e870bea54bf7c6e484` | `01adebd216646e4593356cc120d991af90cd8677` |

Integrated runtime-source ranges: infrastructure `888036002b5f05189ead65d73cab61e2241c44cb..92a6b1e0c6a953d12e4ad66bbc8213f7c36863ec`; frontend `3fd50c816b7d2070851866b93c7ca410b3b574dc..2c760f44c4613defb58f1f4d9349131e2632ee5f`; backend documentation `fac9aa87835147627a448e0b025434675cf5a7e7..01adebd216646e4593356cc120d991af90cd8677`. This final evidence-only update does not change the deployed runtime source.

After the routing apply, a fresh locked remote-state plan with both shared flags enabled returned exit 0 and **no changes**. Task-owned temporary test containers and gateway volumes were removed; no temporary Buildx builder remains. The existing local PostgreSQL service, shared Docker builders and unrelated stopped containers were preserved. Unrelated checkout changes and the mobile checkout were left intact.

## Memory correction — 2026-10-11

At 10:55:31 KST, AWS reported that `uat-backend` in task `3cf150f3a11c48ff8bbf5611ec843ca6` exited 137 with `OutOfMemoryError: container killed due to memory usage`. Its 400 MiB hard limit was exceeded. Since it is essential, ECS replaced the whole shared task, stopping main as well. The replacement reached steady state at 11:02:08 KST. Task memory had reached 90.72% before replacement; this task-level metric does not attribute Java heap versus native memory or prove a leak.

The owner authorized increasing the shared task to 512 CPU/2048 MiB, merging the scoped stack and applying it. Main/UAT limits become 960/896 MiB; JVM options and application images stay unchanged. Retaining the small heaps prioritizes native/runtime headroom. Keeping 1 GiB or raising only task memory leaves inadequate or unchanged container limits. Separate tasks would isolate restarts but are outside this approved single-task resize. Shared restart risk and the need for sustained workload observation remain.

The deployment renderer requires exactly the approved task and application limits, retains immutable deployed main/pinned UAT images, and preserves the existing generation, file mounts, restricted roles, health grace and recovery guard. Non-shared main, standalone UAT, migration and operator task capacities are unchanged. Apply the reviewed task template through `apply.yml`, then adopt its immutable images with `deploy-shared-uat.yml`; Terraform alone does not update the running service revision.

Local validation and deployed evidence for this correction are recorded separately below. Successful readiness proves current availability, not a long-duration load test or resolution of every possible memory-growth cause.

### Local validation for memory correction

On 2026-10-11, 27 operator guard tests, 23 prototype Terraform mock plans and two bootstrap plans passed. Terraform format/validate, TFLint, actionlint, shell syntax/ShellCheck, tunnel regression tests and the read-only live tunnel preflight passed. Both default and enabled-UAT configuration scans returned zero HIGH/CRITICAL findings. The first local initialization encountered a pre-existing remote-backend cache with the default AWS profile; isolated Terraform data directories completed the backend-disabled validation without modifying remote state. Full main-branch CI and the live rollout remain separate gates.
