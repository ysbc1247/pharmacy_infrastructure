# Prototype deployment runbook

This runbook is the operator boundary for the PharmNote prototype. The repository is ready to format, validate, lint, scan, and plan. No command in this document has been executed against AWS as part of the implementation task.

## 1. Prerequisites

- An AWS account and a locally authenticated administrative identity for the one-time bootstrap.
- AWS CLI, Terraform 1.15.x, GitHub CLI, and access to the four private repositories.
- GitHub environments named `prototype` and `prototype-apply` in the infrastructure repository. Configure required reviewers on `prototype-apply` before enabling its workflow.
- A globally unique S3 state bucket name.
- Expo, Apple Developer, and Google Play accounts only when native store delivery is ready.

Confirm the intended AWS identity before any write:

```bash
aws sts get-caller-identity
aws configure get region
```

Expected region: `ap-northeast-2`.

## 2. Validate locally without cloud writes

```bash
terraform fmt -check -recursive
terraform -chdir=bootstrap init -backend=false -input=false
terraform -chdir=bootstrap validate
terraform -chdir=environments/prototype init -backend=false -input=false
terraform -chdir=environments/prototype validate
tflint --init
tflint --recursive --format compact
trivy config --severity HIGH,CRITICAL --exit-code 1 --quiet .
actionlint .github/workflows/*.yml
```

The two Trivy exceptions are documented in `.trivyignore`: the internal ALB HTTP hop and the Fargate task's outbound HTTPS access. Neither exception makes the database, ALB, or ECS container port public.

## 3. One-time bootstrap — explicit authorization required

Stop here unless the operator has explicitly authorized AWS resource creation.

Create a local uncommitted `bootstrap/terraform.tfvars` from the example, then inspect the exact plan:

```bash
cp bootstrap/terraform.tfvars.example bootstrap/terraform.tfvars
terraform -chdir=bootstrap init
terraform -chdir=bootstrap plan -out=bootstrap.tfplan
terraform -chdir=bootstrap show bootstrap.tfplan
```

Only after review, apply the saved plan:

```bash
terraform -chdir=bootstrap apply bootstrap.tfplan
terraform -chdir=bootstrap output
```

The bootstrap creates the KMS-encrypted state bucket, GitHub OIDC provider, and infrastructure GitHub role. The role may create service-linked roles only for the AWS services in this prototype, which prevents a first-use environment apply from failing in a fresh account. Secure the local `bootstrap/terraform.tfstate`; it is ignored by Git and is the recovery record for the bootstrap resources.

## 4. Configure protected infrastructure environments

Set these GitHub environment variables in both `prototype` and `prototype-apply` for `pharmacy_infrastructure`:

| Variable | Source |
| --- | --- |
| `AWS_REGION` | `ap-northeast-2` |
| `AWS_ROLE_ARN` | bootstrap output `terraform_github_role_arn` |
| `TF_STATE_BUCKET` | bootstrap output `state_bucket_name` |
| `OIDC_PROVIDER_ARN` | bootstrap output `github_oidc_provider_arn` |

Keep `prototype-apply` protected by a required reviewer. The plan workflow is manual and read/write only as needed by Terraform planning. The apply workflow is also manual, rejects any confirmation other than exactly `APPLY`, and waits at the protected environment gate. Never store AWS access keys in repository secrets.

## 5. Plan and apply the environment

Run **Terraform Plan** from the infrastructure repository and review the complete plan. A normal first plan includes the VPC and networking, API Gateway and VPC Link, private ALB, ECS/ECR, RDS, EFS, Amplify, Secrets Manager, logs, and deployment IAM roles.

When separately authorized, run **Terraform Apply**, type `APPLY`, approve the protected environment, and watch the exact plan created immediately before apply. The ECS service intentionally remains at desired count zero because no image exists yet.

Capture the outputs:

```bash
terraform -chdir=environments/prototype output
```

## 6. Configure application deployment environments

Create a protected GitHub environment named `prototype` in each application repository.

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

Mobile variables and secrets:

| Name | Source |
| --- | --- |
| variable `EXPO_PUBLIC_API_BASE_URL` | Terraform output `mobile_api_base_url` |
| variable `EXPO_PROJECT_ID` | EAS project created by `eas init` |
| secret `EXPO_TOKEN` | Expo account access token scoped for CI |

The mobile repository never receives AWS credentials.

## 7. First deployment order

1. Run backend CI on its reviewed deployment branch.
2. Manually dispatch the backend ECS deployment. It builds and pushes the immutable commit image, registers a new task definition, raises desired count to one, waits for service stability, and probes API Gateway readiness.
3. Manually dispatch the frontend Amplify deployment. It builds with the API Gateway URL, uploads the exact `dist` archive, waits for Amplify success, and probes the application URL.
4. Initialize the Expo project once, configure the mobile GitHub environment, then use EAS Update for compatible JavaScript/assets or manually request a production build and store submission.

Push-to-main deployment triggers are intentionally enabled only after the application deployment workflow has been reviewed and its protected environment variables exist. A missing value fails before any cloud mutation.

## 8. Runtime verification

```bash
curl --fail --show-error --silent "$BACKEND_HEALTH_URL"
curl --fail --show-error --silent "$FRONTEND_URL" >/dev/null
aws ecs describe-services --cluster "$ECS_CLUSTER" --services "$ECS_SERVICE"
aws elbv2 describe-target-health --target-group-arn "$TARGET_GROUP_ARN"
```

Also verify login with the approved prototype account, web API calls without mixed-content errors, mobile API calls, and signature upload/read after an ECS task replacement. The prototype runs Liquibase `dev` contexts for demo data; do not reuse that setting for production.

## 9. Rollback and stop controls

Backend rollback uses the prior ECS task definition revision:

```bash
aws ecs update-service --cluster "$ECS_CLUSTER" --service "$ECS_SERVICE" --task-definition "$PREVIOUS_TASK_DEFINITION"
aws ecs wait services-stable --cluster "$ECS_CLUSTER" --services "$ECS_SERVICE"
```

Stop API compute without deleting data:

```bash
aws ecs update-service --cluster "$ECS_CLUSTER" --service "$ECS_SERVICE" --desired-count 0
```

Do not run `terraform destroy` casually. RDS is prototype-configured to skip a final snapshot, while the state bucket and KMS key use `prevent_destroy`. A teardown requires an explicit backup decision, a reviewed destroy plan, and separate authorization.
