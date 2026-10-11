# Permanent UAT retirement and main capacity

Decision: 2026-10-11, Asia/Seoul. The owner requested permanent UAT shutdown and retained main at 0.5 vCPU / 2 GiB. This supersedes the shared-task capacity proposal merged earlier the same day, which had not been applied.

## Reason and resulting boundary

UAT exhausted its 400 MiB container limit in shared revision 102 (exit 137, AWS `OutOfMemoryError`) at 10:55:31 KST. Its essential-container failure restarted both applications. Retiring the UAT process removes that shared restart dependency. Main keeps one Fargate task, one public IPv4 and the existing immutable backend image; its application limit becomes 1792 MiB with the existing 224 MiB Java heap and 20/2 Tomcat threads. The tunnel reserves 16 MiB. The gateway and UAT containers, UAT mounts and shared credential grants disappear.

The existing RDS instance, logical UAT generations, EFS files, parameter values, DNS/API objects and static UAT web branch are retained. This is runtime retirement, not a data purge. The UAT API's route, stage and domain mapping are removed, so neither the custom domain nor the execute-api endpoint can serve an application. The standalone UAT service stays at zero. Both the protected workflow and its Python launcher refuse UAT lifecycle actions while retired. Future QA or application releases must not implicitly reactivate it.

## Apply and deployment

In both GitHub environments `prototype` and `prototype-apply`, set `UAT_RETIRED=true`, `UAT_SHARED_TASK_ENABLED=false`, `UAT_SHARED_ROUTING_ENABLED=false`. Retain `UAT_ENABLED=true`, `MAIN_RUNTIME_ENFORCED=true` and the existing clone identifier to preserve stored resources.

1. Merge the immediate-parent stack using SHA-guarded merge commits and wait for main CI.
2. Dispatch trusted-main `plan.yml`. Review the exact resource changes: new main/operator templates, removal of UAT route/stage/mapping and shared grants, with no RDS/EFS/data deletion.
3. Dispatch `apply.yml` with confirmation `APPLY`; its protected job applies its own exact saved plan. Terraform intentionally does not select the deployed ECS revision.
4. Dispatch trusted-main `retire-uat.yml`, passing `rollback_task_definition=arn:aws:ecs:ap-northeast-2:876340401311:task-definition/pharmnote-prototype-backend:98` only after re-verifying that revision is ACTIVE, main-only and uses the same deployed immutable main image.
5. The retirement workflow checks image scan results, registers the main-only definition, marks control state `retiring`, replaces the service at desired count one, verifies exact task/container and public readiness, then records `retired`, `runtimeMode=main-only`, `verified=true`, `memory=2048`.

During this one-task replacement main may briefly be unavailable. Automatic rollback to the old shared task is disabled during the transition. On failure the workflow explicitly deploys the verified main-only fallback and reports failure. Revision 98 is a 1 GiB emergency fallback, so its recovery is not completion of the requested 2 GiB configuration; resolve the failure and deploy the reviewed 2 GiB definition. Never restore shared UAT to recover main.

## Validation before deployment

- Terraform prototype: 25 tests passed, including no UAT route/sidecar, retained generation resources, capacity and incompatible shared-mode rejection.
- Python operator/rollout guards: 34 tests passed, including all retired lifecycle actions and main-only failure recovery.
- Terraform validation, formatting, TFLint and actionlint passed.
- Trivy retired configuration: zero HIGH/CRITICAL findings.
- Existing bootstrap tests and tunnel checks passed during this change session; the final main CI repeats all required checks and the synthetic PostgreSQL clone rehearsal.

## Cost

Seoul Linux/ARM Fargate rates verified through AWS Price List API on 2026-10-11: CPU $0.04656/vCPU-hour; memory $0.00511/GiB-hour. At 730 hours, main compute is `(0.5 × 0.04656 + 2 × 0.00511) × 730 = $24.455/month`, an increase of $3.7303 versus the old 1 GiB shared task. Removing the UAT process does not further lower that fixed task charge. Existing IPv4, RDS, storage, logs, hosting, tax and exchange-rate effects are separate. See the bilingual [cost ledger](../../operations/infrastructure-costs/README.md).

## Live evidence

Verified at **2026-10-11 11:52:47 KST (Asia/Seoul)** against live AWS and public HTTPS:

- Main service desired/running/pending = **1/1/0**, one completed deployment, task **`pharmnote-prototype-backend:104`**, task ID `8a970c98ff0e4cf1883c83c74b573829`, ECS health `HEALTHY`.
- Task allocation **512 CPU units / 2048 MiB**; exactly `backend` and `rds-tunnel`. Main image remains `sha256:b27b85181fb788d894c73f615c20c18e6ef5225ffb3343cfac9c6af0cfd94d95`.
- Standalone UAT desired/running/pending = **0/0/0**. The entire cluster has only the main task running. No UAT route, stage, domain mapping or schedule remains.
- UAT operator template revision **46** has `UAT_RETIRED=true` and shared mode false. Control journal is `retired`, `main-only`, `verified=true`, `memory=2048`, pointing to revision 104.
- Main readiness **200 / UP**; `pharm-note.com` and `dapharm.pharm-note.com` **200**. Main browser preflight **200**, with the exact company origin and all six required request headers allowed.
- UAT custom API readiness **403 Forbidden**; direct AWS execute-api readiness **404 Not Found**. Neither serves main or UAT application traffic.
- RDS remains **available, db.t4g.micro, 20 GiB**. Stored UAT generations were not purged.
- CloudWatch main task memory averaged **25.20%** at 11:50 and 11:51 KST after startup. This is a short observed post-deployment sample, not a load-test result.
- Spring Boot started on port 8080 in 124.588 seconds. The one-task replacement stopped the old shared task at 11:45:54 KST; public main readiness was observed recovered by 11:50 KST. The emergency 1 GiB fallback was not used.

| Workflow | Result | Source |
| --- | --- | --- |
| [Infrastructure CI](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/38105908023) | Passed all three jobs | `e200767146de5b1c1e6fd9cd17068a288e290bcf` |
| [Reviewed plan](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/38105922375) | 2 add, 3 change, 4 destroy; no stored data deletion | Same retirement source |
| [Terraform apply](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/38106094783) | Passed; main template 103 and operator 46 | Same retirement source |
| [Main-only retirement](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/38106168389) | Passed; deployed main 104 and verified retired journal | Same retirement source |


## API Gateway retirement correction

The first apply removed the final route, but AWS reported `Unable to deploy API because no valid routes exist in this API`; its previous deployment still answered readiness. Live verification caught this before the new main-only task became ready. The operator immediately removed the exact UAT domain mapping `01q1xu` and `$default` stage on API `2cwlnirdf7` on 2026-10-11 to prevent the old UAT integration from reaching main. No main route, stage or mapping changed. The follow-up Terraform change also removes both objects whenever retired and extends the existing retirement test. Refresh/apply must reconcile this intentional emergency deletion into state. Check public responses independently from an empty `get-routes` result.

## Guarded merge ledger

Every row used a fresh full head SHA with `gh pr merge --merge --match-head-commit`. Stacks merged tip to immediate parent; each base shard was its stack's only main mutation. No unrelated PR was merged or parent branch deleted.

| Repository / PR | Head branch → immediate base | Guarded head | Merge commit |
| --- | --- | --- | --- |
| [pharmacy_infrastructure #119](https://github.com/ysbc1247/pharmacy_infrastructure/pull/119) | `docs/shared-task-memory` → `test/shared-task-memory` | `3b32cfad09eb968f4c8785c1c48e10d148687fdf` | `97d09cf8c7b47e239ca272beb42fc4954c28d96f` |
| [pharmacy_infrastructure #118](https://github.com/ysbc1247/pharmacy_infrastructure/pull/118) | `test/shared-task-memory` → `fix/shared-task-memory` | `97d09cf8c7b47e239ca272beb42fc4954c28d96f` | `049f50fc30c845a79a8de4fd2677831c1770708a` |
| [pharmacy_infrastructure #117](https://github.com/ysbc1247/pharmacy_infrastructure/pull/117) | `fix/shared-task-memory` → `main` | `049f50fc30c845a79a8de4fd2677831c1770708a` | `bd93aa1fa636b91d981eebc52501cb3f90340c2e` |
| [pharmacy_backend #458](https://github.com/ysbc1247/pharmacy_backend/pull/458) | `docs/shared-task-memory` → `main` | `944364f7fbe7366fe0f737f5231289bef55ca736` | `62d8e06b4db9c22a9331b0ed3028a8668ab0d735` |
| [pharmacy_infrastructure #122](https://github.com/ysbc1247/pharmacy_infrastructure/pull/122) | `docs/retire-uat-runtime` → `test/retire-uat-runtime` | `ae2b14291024d077aed0a4f06350d83e1ef77e9c` | `f1dfcb86b52a202892abc5164f4354e690777a86` |
| [pharmacy_infrastructure #121](https://github.com/ysbc1247/pharmacy_infrastructure/pull/121) | `test/retire-uat-runtime` → `fix/retire-uat-runtime` | `f1dfcb86b52a202892abc5164f4354e690777a86` | `4326ff273b8f2bb3eab36e9db696af158039f500` |
| [pharmacy_infrastructure #120](https://github.com/ysbc1247/pharmacy_infrastructure/pull/120) | `fix/retire-uat-runtime` → `main` | `4326ff273b8f2bb3eab36e9db696af158039f500` | `e200767146de5b1c1e6fd9cd17068a288e290bcf` |
| [pharmacy_backend #459](https://github.com/ysbc1247/pharmacy_backend/pull/459) | `docs/retire-uat-runtime` → `main` | `00da5830a920d371b5081df95f4c3993ca0e1b47` | `d4f24668a087190621cbf8112ed5d8974ec4b365` |
| [pharmacy_infrastructure #123](https://github.com/ysbc1247/pharmacy_infrastructure/pull/123) | `fix/retired-uat-api-stage` → `main` | `c125db12f3edd1caa701bac47ad5f587756d9771` | `161af0fcbc2dc83cf90679fd80cd080a443bcf16` |

Infrastructure implementation range: `a926d9643f35ba34a762fd00033be5bb896ce219..161af0fcbc2dc83cf90679fd80cd080a443bcf16`. Backend documentation range: `01adebd216646e4593356cc120d991af90cd8677..d4f24668a087190621cbf8112ed5d8974ec4b365`. The original shared-memory PRs are retained in history but their shared 2 GiB runtime was never applied; retirement superseded that proposal before apply. This evidence-only follow-up changes no infrastructure.

## Final reconciliation

[API correction CI](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/38106306339) passed all three jobs for `161af0fcbc2dc83cf90679fd80cd080a443bcf16`. The [reviewed reconciliation plan](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/38106328243) reports **No changes. Your infrastructure matches the configuration.** UAT also has no ECS autoscaling target. [State reconciliation apply](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/38106788077) succeeded with **0 added, 0 changed, 0 destroyed**; the saved Terraform state now reflects retirement. Main stayed on revision 104.

Final live recheck at `2026-10-11T02:57:56.816838+00:00` repeated all ECS, public HTTP, CORS, database, control-journal and UAT route/stage/mapping/schedule assertions successfully. No task-owned PostgreSQL fixture or gateway test container remains; shared Docker builders, unrelated Testcontainers and the existing local database were preserved. Both repositories returned to `main` after their implementation merges; unrelated backend untracked files were preserved.
