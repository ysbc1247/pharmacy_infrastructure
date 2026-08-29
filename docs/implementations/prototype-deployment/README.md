# Prototype deployment runbook

This is the operator boundary for PharmNote infrastructure. Repository validation is safe; AWS writes require separate explicit authorization. Local database access is documented in the [private RDS access runbook](../../operations/rds-access/README.md).

## 1. Prerequisites

- AWS CLI, Terraform 1.15.x, TFLint, Trivy, actionlint, GitHub CLI, and access to the four private repositories.
- An authenticated administrative AWS identity for the one-time bootstrap.
- GitHub environments `prototype` and `prototype-apply` in the infrastructure repository. Add required review to `prototype-apply` when the repository billing plan supports private-repository environment protection.
- A globally unique state-bucket name.
- An explicitly authorized `pharm-note.com` registration through Route 53 Domains before any DNS/TLS apply. Registration is non-refundable and automatically creates the hosted zone that Terraform must reuse.
- Expo, Apple Developer, and Google Play access only when native delivery is activated.

### Repository-scoped workflow runner

Every infrastructure workflow job runs on the repository-scoped
`pharmnote-infrastructure-mac` runner with the exact labels `self-hosted`,
`macOS`, `ARM64`, and `pharmnote-infrastructure`. The runner is installed as a
user LaunchAgent from
`/Users/theokim/.github-runners/pharmacy_infrastructure`; it must be online
before CI, security scans, manual plans, or approved applies can start. Do not
replace the labels with a GitHub-hosted runner when the local service is
unavailable.

Verify both GitHub registration and the local service without exposing its
credentials:

```bash
gh api repos/ysbc1247/pharmacy_infrastructure/actions/runners \
  --jq '.runners[] | {name,status,busy,labels:[.labels[].name]}'
launchctl list | grep actions.runner.ysbc1247-pharmacy_infrastructure
```

If the service is stopped, restart it from its runner directory with
`./svc.sh start`. Re-registration requires a fresh short-lived token obtained
through GitHub's runner administration API; never print, document, or commit
that token or the runner's generated credential files.

Confirm the intended account and region before any cloud write:

```bash
aws sts get-caller-identity
aws configure get region
```

The expected region is `ap-northeast-2`.

### Local IAM file boundary

Never place an AWS access key in this repository or in `terraform.tfvars`. The AWS CLI reads profiles from `/Users/theokim/.aws/config`; use an AWS IAM Identity Center/SSO profile there when available. The legacy access-key file is `/Users/theokim/.aws/credentials`, but a long-lived user key is not part of this architecture. Select a profile for an operator session with `export AWS_PROFILE=<profile>` and verify it with `aws sts get-caller-identity` before planning.

`bootstrap/terraform.tfvars` is the only local repository input file needed for bootstrap. It contains the globally unique state bucket name and optional non-secret naming values, never credentials.

## 2. Validate without AWS writes

```bash
terraform fmt -check -recursive
terraform -chdir=bootstrap init -backend=false -input=false
terraform -chdir=bootstrap validate
terraform -chdir=bootstrap test
terraform -chdir=environments/prototype init -backend=false -input=false
terraform -chdir=environments/prototype validate
terraform -chdir=environments/prototype test
bash -n scripts/rds-tunnel.sh
shellcheck scripts/rds-tunnel.sh
./scripts/rds-tunnel.sh --help
scripts/tests/rds-tunnel.sh
tflint --init
tflint --recursive --format compact
trivy config --severity HIGH,CRITICAL --exit-code 1 --quiet .
actionlint .github/workflows/*.yml
```

The mock tests prove that bootstrap creates or reuses the account-wide GitHub OIDC provider correctly, the default environment plans the `pharm-note.com` apex, `dapharm.pharm-note.com` company hostname, API domain, and both region-specific certificates; the company label can be disabled independently; the explicit empty-domain fallback creates no public Route 53 or ACM resources; an existing hosted zone is reused rather than duplicated; and the RDS tunnel prerequisites remain enabled without making the database public.

## 3. Bootstrap — explicit authorization required

Create uncommitted `bootstrap/terraform.tfvars`, inspect the saved plan, and apply only after approval:

```bash
cp bootstrap/terraform.tfvars.example bootstrap/terraform.tfvars
terraform -chdir=bootstrap init
terraform -chdir=bootstrap plan -out=bootstrap.tfplan
terraform -chdir=bootstrap show bootstrap.tfplan
terraform -chdir=bootstrap apply bootstrap.tfplan
terraform -chdir=bootstrap output
```

Before planning, list the account's OIDC providers. If the GitHub Actions provider already exists, set its ARN in the uncommitted input file so bootstrap reuses it:

```bash
aws iam list-open-id-connect-providers
```

```hcl
github_oidc_provider_arn = "arn:aws:iam::<account-id>:oidc-provider/token.actions.githubusercontent.com"
```

When that input is empty, bootstrap creates the provider. The bootstrap always creates KMS-encrypted state storage and the infrastructure role. The role can manage the exact prototype tunnel operator group and only users under the dedicated operator path/name prefix, including their group policies, managed-policy attachment, and membership. It cannot create access keys or manage account-wide IAM users/groups. Secure bootstrap's local state; it is the recovery record for the remote-state control plane.

## 4. Configure infrastructure environments

Set these in both infrastructure GitHub environments:

| Variable | Value/source |
| --- | --- |
| `AWS_REGION` | `ap-northeast-2` |
| `AWS_ROLE_ARN` | `terraform_github_role_arn` |
| `TF_STATE_BUCKET` | `state_bucket_name` |
| `OIDC_PROVIDER_ARN` | `github_oidc_provider_arn` |
| `DOMAIN_NAME` | optional override; workflow default is `pharm-note.com` |
| `ROUTE53_ZONE_ID` | use the hosted-zone ID created automatically by the Route 53 Domains registration; leave empty only for a pre-registration review plan |

The committed prototype default `tenant_frontend_subdomain = "dapharm"` adds the company entry point without another GitHub environment variable. Override it only in a reviewed Terraform input; set it explicitly to empty to retain an apex-only custom domain.

The manual apply workflow accepts only the exact confirmation `APPLY` and uses the dedicated `prototype-apply` environment. Never configure AWS access keys.

Amplify must keep the Terraform-managed `200` SPA rewrite from extensionless client routes to `/index.html`. The source expression excludes JavaScript, CSS, images, fonts, source maps, and other static file extensions so a missing asset remains an error. After apply, verify both `/` and a nested React Router path such as `/admin/products` return HTTP 200 and the same current `index.html`; an Amplify job marked `SUCCEED` is insufficient if nested navigation still returns 404.

The prototype ECS task explicitly sets `AUTH_PROTOTYPE_ADMIN_SHORTCUT_ENABLED=true` so three rapid web-logo presses can request the seeded demonstration administrator without placing its password in the Amplify bundle. This is a prototype-only exception: the backend still requires the exact configured frontend origin, fixed `demo` tenant and admin role, rate-limits the source IP, and audits success or rejection. Every other environment must retain the backend default of `false`.

GitHub may issue either a legacy name-based OIDC subject or an immutable subject containing the owner and repository numeric IDs. The trust policies contain both exact forms and no wildcard IDs. Verify the configured IDs before changing repository ownership or replacing a repository:

```bash
gh api user --jq '{login, id}'
gh api repos/<owner>/<repository> --jq '{full_name, id}'
```

On GitHub plans that do not support protection rules for private-repository environments, the typed `APPLY` input remains the available no-cost deployment gate. The API returns HTTP 422 if a required reviewer is configured without plan support; do not claim the environment is review-protected in that case.

## 5. Plan and apply the base environment

Run **Terraform Plan** and review the complete remote-state plan. Before registration, the default review plan includes a new `pharm-note.com` public zone, two ACM certificates and validations, Amplify associations for the apex and `dapharm`, the API Gateway custom domain/mapping, A/AAAA aliases, the three-origin CORS update, and a new immutable ECS task-definition revision. Do not apply that pre-registration plan: Route 53 Domains creates the authoritative zone automatically. After registration, set `ROUTE53_ZONE_ID` and generate a fresh plan that reuses it.

The first apply creates the VPC, public ECS egress subnets, isolated private subnets, API Gateway/VPC Link/Cloud Map path, ECS/ECR, protected RDS and EFS, Amplify, secrets, logs, and deployment roles. ECS remains at desired count zero until the first image exists.

Capture outputs:

```bash
terraform -chdir=environments/prototype output
```

For a newly provisioned human RDS tunnel operator, create the one-time console login profile only after apply. Keep the generated password out of logs and Terraform state; use the exact owner command in the [RDS access runbook](../../operations/rds-access/README.md#owner-bootstrap-a-new-operator-login). The teammate then follows the [teammate setup README](../../operations/rds-access/teammate/README.md), changes the password, enrolls MFA, and uses temporary `aws login` credentials.

Terraform registers a new task-definition revision containing the `rds-tunnel` sidecar, while the backend deployment workflow owns the service's runtime task definition and application image. After applying a sidecar change, run the backend `Deploy prototype backend` workflow once so it renders the current immutable application image into the latest infrastructure definition and updates the service. Then run the read-only tunnel check:

```bash
gh workflow run deploy-ecs.yml --repo ysbc1247/pharmacy_backend --ref main
gh run list --repo ysbc1247/pharmacy_backend --workflow deploy-ecs.yml --limit 1
./scripts/rds-tunnel.sh check
```

If a task definition already contains the sidecar but the running task predates ECS Exec, use the documented rolling replacement:

```bash
./scripts/rds-tunnel.sh start --refresh-task
```

Do not use AWS CLI to make RDS public or add a temporary database security-group rule. The [RDS access runbook](../../operations/rds-access/README.md) is the only approved local database path.

## 6. `pharm-note.com` activation record and future runbook

Activation completed on 2026-08-23. Route 53 Domains registered `pharm-note.com` for $16/year with auto-renew enabled and created hosted zone `Z04499632K1VT0S8NJYB3`. The approved Terraform apply reused that zone; both ACM certificates are issued, the API Gateway custom domain and Amplify association are available, and the post-apply plan is empty.

Registration remains an explicit, non-refundable purchase outside this Terraform stack because it requires operator-supplied contact data. Route 53 automatically creates and delegates a hosted zone during registration. For a future domain or replacement environment, use this reviewed sequence:

1. Recheck the exact `pharm-note.com` spelling, live availability, and price immediately before purchase.
2. With separate purchase authorization, register the domain for one year in account `876340401311`, keeping privacy protection and auto-renew enabled.
3. Wait for registration success and record the automatically created hosted-zone ID. Do not create a second zone manually or through the pre-registration Terraform plan.
4. Set `ROUTE53_ZONE_ID` to that ID in both infrastructure GitHub environments.
5. Re-run the complete Terraform plan and verify the existing zone is reused and the only replacement is the expected immutable ECS task-definition revision caused by the additive CORS origin.
6. With separate apply authorization, apply the fresh plan. Verify ACM issuance for the apex and Dapharm SAN, both Amplify hostname associations, `api.pharm-note.com` A/AAAA aliases, TLS 1.2, API mapping, and CORS from the managed Amplify URL, `https://pharm-note.com`, and `https://dapharm.pharm-note.com`.
7. Copy the new URL outputs into the protected application environments. Deploy backend, then frontend, then perform a separately authorized compatible EAS update/build when mobile should cut over.

The applied 2026-08-23 base URLs are `https://pharm-note.com` and `https://api.pharm-note.com`. Backend deployment run `32609142704` and frontend deployment run `32609652902` succeeded; the apex and nested SPA route return HTTPS 200, API readiness returns HTTPS 200, and CORS allows the apex. The reviewed configuration now also declares `https://dapharm.pharm-note.com`, but the hostname remained unresolved at the pre-change check and is not live evidence until a new authorized apply and backend/frontend deployment complete. The managed Amplify origin and API Gateway endpoint remain available during migration and rollback; retiring them is a separate reviewed change. Mobile was intentionally not redeployed, and no email records were configured.

## 7. Configure application repositories

Create a protected `prototype` environment in each application repository.

Backend variables:

| Variable | Terraform output |
| --- | --- |
| `AWS_REGION` | `aws_region` |
| `AWS_ROLE_ARN` | `backend_deploy_role_arn` |
| `ECR_REPOSITORY` | `ecr_repository_name` |
| `ECS_CLUSTER` | `ecs_cluster_name` |
| `ECS_SERVICE` | `ecs_service_name` |
| `ECS_TASK_FAMILY` | `ecs_task_family` |
| `ECS_CONTAINER_NAME` | `ecs_container_name` |
| `BACKEND_HEALTH_URL` | `backend_health_url` |

Frontend variables:

| Variable | Terraform output |
| --- | --- |
| `AWS_REGION` | `aws_region` |
| `AWS_ROLE_ARN` | `frontend_deploy_role_arn` |
| `AMPLIFY_APP_ID` | `amplify_app_id` |
| `AMPLIFY_BRANCH` | `amplify_branch_name` |
| `VITE_API_BASE_URL` | `backend_base_url` |
| `FRONTEND_URL` | `frontend_url` |

Mobile configuration:

| Name | Source |
| --- | --- |
| variable `EXPO_PUBLIC_API_BASE_URL` | `mobile_api_base_url` |
| variable `EXPO_PROJECT_ID` | EAS project created by `eas init` |
| secret `EXPO_TOKEN` | Expo access token scoped for CI |

The mobile repository receives no AWS credential.

### GitHub environment store map

Create keys under **repository Settings → Environments → the named environment**. Use environment variables for identifiers and URLs because they are not credentials; use environment secrets only for secret tokens.

| Repository | Environment | Store | Key names |
| --- | --- | --- | --- |
| `pharmacy_infrastructure` | `prototype` | variables | `AWS_REGION`, `AWS_ROLE_ARN`, `TF_STATE_BUCKET`, `OIDC_PROVIDER_ARN`; omit `DOMAIN_NAME` to use `pharm-note.com`; set `ROUTE53_ZONE_ID` to the zone created by Route 53 registration before apply; while SES is sandboxed set `INVITATION_SANDBOX_RECIPIENT_ADDRESSES` to a JSON array of exact verified addresses |
| `pharmacy_infrastructure` | `prototype-apply` | variables | same required keys, domain defaults, zone-ownership rule, and SES sandbox recipient JSON array as `prototype` |
| `pharmacy_backend` | `prototype` | variables | `AWS_REGION`, `AWS_ROLE_ARN`, `ECR_REPOSITORY`, `ECS_CLUSTER`, `ECS_SERVICE`, `ECS_TASK_FAMILY`, `ECS_CONTAINER_NAME`, `BACKEND_HEALTH_URL` |
| `pharmacy_frontend` | `prototype` | variables | `AWS_REGION`, `AWS_ROLE_ARN`, `AMPLIFY_APP_ID`, `AMPLIFY_BRANCH`, `VITE_API_BASE_URL`, `FRONTEND_URL` |
| `pharmacy_mobile` | `prototype` | variables | `EXPO_PROJECT_ID`, `EXPO_PUBLIC_API_BASE_URL` |
| `pharmacy_mobile` | `prototype` | secret | `EXPO_TOKEN` |

Do not create GitHub keys named `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, or `AWS_SESSION_TOKEN`. AWS workflows obtain short-lived credentials from `AWS_ROLE_ARN` through OIDC.

`INVITATION_SANDBOX_RECIPIENT_ADDRESSES` is a temporary least-privilege bridge for the SES sandbox, not an application mailing list. Keep both environments identical, include only identities whose live SES status is verified in `ap-northeast-2`, and restore the value to `[]` only after the account reports production access and a reviewed plan removes the recipient identity resources and condition.

## 8. First deployment and verification

Deploy backend, frontend, then mobile. The backend publishes the immutable reviewed image to ECR, starts one ECS task, waits for stability, and probes API Gateway. The frontend uploads the exact tested archive and probes Amplify. Mobile pushes may publish a compatible EAS Update; builds/submissions remain explicit manual operations.

Docker Buildx reads the repository manifest while finalizing an ECR push, so the repository-scoped backend deployment role requires `ecr:BatchGetImage` as well as the upload, image-description, and scan actions. A denial at `Push image to ECR` must be corrected in Terraform; never work around it with a long-lived AWS key or an administrator role.

Amplify's `CreateDeployment` authorization is evaluated against the branch deployment ARN, not only the app or branch ARN. The frontend deployment role therefore permits only `CreateDeployment`, `StartDeployment`, and `GetJob` on the Amplify app, `main` branch, `branches/main/deployments/*`, and `branches/main/jobs/*`. If artifact upload fails with an `AccessDeniedException`, verify these exact Terraform-managed resources; do not broaden the role to `Resource = "*"` or add AWS keys to GitHub.

Operator verification:

```bash
curl --fail --show-error --silent "$BACKEND_HEALTH_URL"
curl --fail --show-error --silent "$FRONTEND_URL" >/dev/null
aws ecs describe-services --cluster "$ECS_CLUSTER" --services "$ECS_SERVICE"
aws servicediscovery discover-instances --namespace-name pharmnote-prototype.internal --service-name backend
aws ecr describe-images --repository-name "$ECR_REPOSITORY"
```

Also verify login, web and mobile API calls, CORS, and signature upload/read after replacing the ECS task. Prototype Liquibase `dev` contexts are demonstration-only.

## 9. Rollback, stop, and data safety

Rollback to a retained task definition whose ECR image still exists:

```bash
aws ecs update-service --cluster "$ECS_CLUSTER" --service "$ECS_SERVICE" --task-definition "$PREVIOUS_TASK_DEFINITION"
aws ecs wait services-stable --cluster "$ECS_CLUSTER" --services "$ECS_SERVICE"
```

Stop compute without deleting data:

```bash
aws ecs update-service --cluster "$ECS_CLUSTER" --service "$ECS_SERVICE" --desired-count 0
```

Terraform destroy is intentionally blocked by RDS deletion protection and EFS/state `prevent_destroy`. Teardown requires an explicit database snapshot and EFS backup decision, a reviewed state change that removes those guards, and separate authorization. Do not weaken those controls merely to make destroy convenient.
