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

Deployment pending at the time this implementation record was created. A merged template is not evidence of live retirement; append the final workflow runs, actual task revision, public probes and service counts after deployment.

## API Gateway retirement correction

The first apply removed the final route, but AWS reported `Unable to deploy API because no valid routes exist in this API`; its previous deployment still answered readiness. Live verification caught this before the new main-only task became ready. The operator immediately removed the exact UAT domain mapping `01q1xu` and `$default` stage on API `2cwlnirdf7` on 2026-10-11 to prevent the old UAT integration from reaching main. No main route, stage or mapping changed. The follow-up Terraform change also removes both objects whenever retired and extends the existing retirement test. Refresh/apply must reconcile this intentional emergency deletion into state. Check public responses independently from an empty `get-routes` result.
