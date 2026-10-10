# Main and UAT in the existing Fargate task

Decision: 2026-10-10, Asia/Seoul. The owner requested permanent UAT availability without additional cloud capacity and explicitly accepted reduced stability from sharing the main ECS task. Source configuration is distinct from the live rollout evidence appended below.

## Cause and design

The standalone UAT service automatically stopped after its 60-minute session at 2026-10-10 01:46:46 KST. At investigation, `backend-uat` had desired/running/pending counts 0/0/0, while API Gateway returned its bare HTTP 500 and the web client advised checking testing hours. The expired control journal still said `running`; that journal was not proof of live compute. Another temporary start would reproduce the same outage at the next deadline.

`uat_shared_task_enabled` puts `backend`, `uat-backend`, `gateway` and `rds-tunnel` in the existing `pharmnote-prototype-backend` task. CPU remains **512 units**, memory **1024 MiB**, running service count **one** and public IPv4 count **one**. The standalone UAT service stays stopped. Both applications use the same currently reviewed image initially; main deployment may later change only its own image, retaining the separately pinned UAT digest.

| Container | Memory limit / reservation | Java heap cap | Listener / purpose |
| --- | ---: | ---: | --- |
| backend | 560 MiB | 224 MiB | 127.0.0.1:8081, main |
| uat-backend | 400 MiB | 128 MiB | 127.0.0.1:8082, UAT |
| gateway | 32 MiB | — | 8080, existing registered ingress |
| rds-tunnel | 16 MiB soft reservation | — | existing operator tunnel |
| gateway-init | 16 MiB, exits before gateway startup | — | initialize private scratch ownership |

The tunnel retains burst access to unused task memory for its managed SSM agent; all containers remain subject to the unchanged 1024 MiB task limit. A read-only session on the existing task measured about 36 MiB for the base SSM agent/worker, plus about 19 MiB per session worker, so a 16 MiB hard limit would break operator access. Application and gateway limits remain hard caps.

Fargate initializes empty bind volumes as root-owned 0755 unless the image declares matching `VOLUME` metadata. The pinned public gateway image has none. A 16 MiB non-essential initializer, reusing the existing tunnel image, changes only the gateway scratch volume to UID/GID 101 and mode 0700, then exits. Gateway startup depends on its successful completion. The integration rehearsal starts with root-owned 0755 storage to verify this exact boundary. See [AWS bind-mount ownership](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/bind-mounts.html).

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
