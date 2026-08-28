# Prototype platform architecture

Status: accepted for the PharmNote prototype

## Decision

PharmNote uses a small managed AWS platform for web and API delivery, PostgreSQL, private signature storage, OCI images, and outbound activation invitations. Expo EAS remains the native mobile delivery boundary.

```mermaid
flowchart LR
  WebUser["Web user at apex or dapharm"] --> DNS["Route 53 for pharm-note.com"]
  Mobile["Expo mobile app"] --> DNS
  DNS --> Amplify["Amplify Hosting and ACM"]
  DNS --> APIGW["API Gateway and regional ACM"]
  WebUser --> Amplify
  Amplify --> APIGW
  Mobile --> APIGW
  APIGW --> Link["Private VPC Link"]
  Link --> Discovery["AWS Cloud Map"]
  Discovery --> ECS["One ECS Fargate API task"]
  ECS --> SES["SES authenticated invitations"]
  SES --> Invitee["Invited user mailbox"]
  ECS --> RDS["Private single-AZ RDS PostgreSQL"]
  ECS --> EFS["Encrypted EFS plus backups"]
  GitHub["GitHub Actions via OIDC"] --> ECR["Immutable ECR images"]
  ECR --> ECS
  Operator["Authorized local DB operator"] --> SSM["Systems Manager port forwarding"]
  SSM --> Tunnel["Writable tunnel sidecar"]
  Tunnel --> RDS
  GitHub --> Amplify
  GitHub --> Terraform["Terraform state in S3"]
  Expo["Expo EAS"] --> Mobile
```

The configured public URLs are `https://pharm-note.com` and `https://dapharm.pharm-note.com` for the same web app, and `https://api.pharm-note.com` for the API. The Dapharm hostname is the company entry point and the frontend maps it to the existing internal `demo` workspace. An explicit empty `domain_name` remains a recovery/test fallback that removes the public Route 53 and ACM nodes and uses the AWS-managed endpoints.

The [complete infrastructure topology](../infrastructure-topology/README.md) expands this overview into source-backed Mermaid views of runtime/data flow, VPC and security boundaries, bootstrap/deployment identity, and the DNS/TLS path.

## Application boundaries

### Web

GitHub Actions installs the locked dependencies, audits, lints, tests, and builds the exact reviewed Vite commit. It zips the contents of `dist` and uploads that immutable artifact through Amplify's manual deployment API. Amplify receives no repository credential.

Amplify keeps its managed URL and associates both the `pharm-note.com` zone apex and `dapharm` prefix with `main`. Its custom certificate is issued in `us-east-1` for the apex with `dapharm.pharm-note.com` as a subject alternative name. The managed Amplify URL, apex, and Dapharm company URL remain allowed CORS origins.

### Backend

GitHub Actions builds and tests the Spring Boot application, creates the production container, and pushes only the immutable commit tag to ECR through an OIDC role. ECS runs the reviewed image as a Fargate task. API Gateway is the sole public API boundary and reaches task IPs and ports returned by AWS Cloud Map through a VPC Link.

Cloud Map replaces the prior private Application Load Balancer. A single-service prototype does not need a dedicated load balancer, and removing it eliminates its fixed hourly and capacity-unit charges without making the ECS port public. ECS container health, deployment circuit-breaker rollback, API throttling, API access logs, and the post-deployment readiness probe remain.

ECS owns Cloud Map instance registration and deregistration for task lifecycle. The service intentionally omits an empty custom-health configuration because AWS does not persist that empty block on read; including it would make Terraform propose replacement of Cloud Map and dependent API Gateway/ECS references on every later plan.

The ECS service begins at desired count zero so Terraform does not depend on a bootstrap image. The first successful deployment raises it to one. The task has a public IP only for outbound HTTPS access without a NAT Gateway; its security group accepts port 8080 only from the VPC Link security group.

Only this prototype task definition enables the backend's passwordless demonstration-admin shortcut. The backend keeps the shortcut disabled by default and enforces the fixed demo identity, exact Amplify origin, per-IP rate limit, and security audit before issuing an ordinary session.

### Invitation email

SES is the outbound delivery boundary for Admin user activation invitations. Terraform verifies the root domain with 2048-bit Easy DKIM, publishes a `bounce.<domain>` custom MAIL FROM MX/SPF pair and monitoring-mode DMARC, grants the ECS task role only `ses:SendEmail` on the exact identity, and injects the verified From address and activation route. The backend owns tokens, content, attempts, and application-visible delivery status.

This selects SES over mailbox hosting or a general email platform because the prototype needs only authenticated transactional sending from the existing AWS runtime. It does not add inbound receipt rules, Mail Manager, dedicated IPs, Virtual Deliverability Manager, or a mailbox. The explicit empty-domain fallback omits all SES, mail DNS, IAM, and runtime-email configuration.

### Data

RDS and EFS live in isolated private subnets across two availability zones. RDS is non-public and accepts PostgreSQL only from ECS. The prototype keeps one small single-AZ database instance, but enables seven-day automated backups, deletion protection, encryption, controlled maintenance windows, and a final snapshot requirement.

Local database administration reuses that same task-to-RDS network path. An IAM-authenticated Systems Manager port-forwarding session targets the task's writable `rds-tunnel` sidecar, and the operator connects only to the registered local loopback port. The backend root filesystem remains read-only because AWS does not support ECS Exec on read-only container filesystems. The non-essential sidecar has a digest-pinned image, no application secrets, and no persistent mounts. This was selected over a public RDS endpoint, bastion, Client VPN, or temporary security-group ingress because it adds no public database path or always-on infrastructure. Secrets Manager remains the credential source; the [RDS access runbook](../../operations/rds-access/README.md) defines the command and handling rules.

Each human tunnel operator receives a persistent, dedicated Terraform-managed IAM user and group membership, not a shared credential. That access remains available until the operator is deliberately removed from Terraform. The user authenticates with a console password, MFA, and AWS CLI `aws login`, which supplies renewable local session credentials without an access key. The group can discover only the tunnel resources, read the one database secret, and start or terminate its own approved port-forwarding sessions. It cannot execute an interactive shell, update ECS, deploy applications, or apply infrastructure.

Private signatures live behind an encrypted EFS access point mounted at `/var/lib/pharmnote/private-data`. EFS automatic backups and `prevent_destroy` protect that data from task replacement and accidental Terraform teardown.

### Mobile

Expo EAS builds signed iOS and Android binaries, publishes runtime-compatible updates, and performs explicitly requested store submissions. Pushes to `main` may publish only a production EAS Update. Native builds and submissions remain manual because signing credentials and store review are external authority boundaries. The mobile client uses the same Terraform `mobile_api_base_url` as the web application.

## DNS and TLS lifecycle

The prototype defaults to `domain_name = "pharm-note.com"`. This activates:

- a protected Route 53 public hosted zone, unless `route53_zone_id` selects an existing zone;
- DNS-validated ACM certificates for `pharm-note.com` plus the exact `dapharm.pharm-note.com` SAN in `us-east-1`, and `api.pharm-note.com` in the prototype region;
- an Amplify domain association mapping the apex and `dapharm` to the same branch using the custom certificate;
- an API Gateway Regional custom domain with TLS 1.2 and dual-stack Route 53 aliases;
- an SES domain identity with Easy DKIM, custom MAIL FROM MX/SPF, and monitoring-mode DMARC records;
- custom URLs in CORS, ECS configuration, deployment health checks, frontend builds, and EAS configuration.

Route 53 Domains supports the `.com` registration, but the non-refundable purchase and registrant contact data remain an explicit operator action outside Terraform. Route 53 creates and delegates a hosted zone automatically during registration. Supply that zone's ID through `route53_zone_id` so Terraform reuses it, then apply the DNS records, certificates, and service associations without creating a duplicate public zone.

The managed Amplify URL, apex, and Dapharm company URL remain in CORS, and the default API Gateway endpoint stays enabled so already-installed mobile builds and rollback paths are not broken. An origin or endpoint can be retired only after every client is proven to use the remaining custom domains. Setting `tenant_frontend_subdomain = ""` retains an apex-only custom domain; setting `domain_name = ""` remains the full managed-endpoint fallback, not the production default.

## Identity, state, and secrets

GitHub Actions assumes repository- and environment-scoped IAM roles through GitHub OIDC. No repository stores long-lived AWS keys. Application deployment roles can mutate only their ECR/ECS or Amplify resources.

Environment state uses a versioned S3 bucket, a rotating customer-managed KMS key, and native S3 lockfiles. Database, JWT, and signature-encryption values are generated by Terraform, stored in Secrets Manager, and injected as individual ECS secret keys. Rotation remains an explicit coordinated redeployment for this prototype.

## Cost boundary

The design deliberately pays for one Fargate task while active, one small RDS instance and storage, API Gateway requests, small Cloud Map/Route 53 namespace usage, the `pharm-note.com` registration and public hosted zone after activation, EFS data/backups, logs, ECR storage, Amplify transfer/build usage, and SES outbound invitation volume. Non-exportable ACM public certificates and SES identity/authentication records add no fixed charge, and neither `api.pharm-note.com` nor `dapharm.pharm-note.com` has a separate registration or hosted-zone fee.

The following are deliberately omitted:

- NAT Gateway and private interface endpoints: public-IP task egress is much cheaper at this scale.
- Application Load Balancer: Cloud Map is sufficient for one ECS service.
- WAF, multi-region, Kubernetes, Redis, and a second always-on task: no current traffic or availability evidence justifies them.
- RDS Multi-AZ: single-AZ plus backups and deletion protection is the prototype compromise.
- Bastion host, Client VPN, and public RDS ingress: ECS Exec and Systems Manager provide the required operator tunnel through the existing private path.
- paid detailed API metrics and ECS Container Insights: retained logs and standard service metrics are sufficient initially.

These omissions are explicit cost decisions, not invisible security gaps. Revisit them when real traffic, recovery objectives, compliance, or availability targets require them.

The dated unit prices, baseline and active scenarios, upgrade deltas, and cost-change recording procedure live in the [bilingual infrastructure cost ledger](../../operations/infrastructure-costs/README.md). Any change to the cost boundary must update that ledger in English and Korean.

## Deployment contracts

All `pharmacy_infrastructure` CI, security, plan, and apply jobs execute on the
repository-scoped `pharmnote-infrastructure-mac` self-hosted macOS ARM64 runner.
Runner availability is an explicit delivery prerequisite; workflows do not
fall back to GitHub-hosted capacity.

| Repository | Quality gate | Delivery target | Protected environment |
| --- | --- | --- | --- |
| `pharmacy_backend` | Gradle build/tests, image build and scan | ECR and ECS | `prototype` |
| `pharmacy_frontend` | audit, lint, tests, Vite build | Amplify Hosting | `prototype` |
| `pharmacy_mobile` | audit, tests, types, Expo Doctor, platform exports | Expo EAS | `prototype` |
| `pharmacy_infrastructure` | fmt, validate, mock plans, TFLint, actionlint, Trivy | Terraform plan/apply | `prototype`, `prototype-apply` |

Terraform outputs are the only source for AWS identifiers and public URLs. Workflows fail on missing configuration instead of guessing an account, region, repository, cluster, or endpoint.

## Primary references

- [API Gateway private integrations with AWS Cloud Map](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-develop-integrations-private.html)
- [API Gateway Regional custom domains](https://docs.aws.amazon.com/apigateway/latest/developerguide/apigateway-regional-api-custom-domain-create.html)
- [Amplify custom domains managed by Route 53](https://docs.aws.amazon.com/amplify/latest/userguide/to-add-a-custom-domain-managed-by-amazon-route-53.html)
- [Amplify custom certificate requirements](https://docs.aws.amazon.com/amplify/latest/userguide/using-certificates.html)
- [ACM overview and pricing behavior](https://docs.aws.amazon.com/acm/latest/userguide/acm-overview.html)
- [GitHub Actions OIDC in AWS](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws)
- [Terraform S3 backend and lockfiles](https://developer.hashicorp.com/terraform/language/backend/s3)
- [Session Manager port forwarding through an ECS task](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-sessions-start.html)
- [Easy DKIM in Amazon SES](https://docs.aws.amazon.com/ses/latest/dg/send-email-authentication-dkim-easy.html)
- [Custom MAIL FROM domains in Amazon SES](https://docs.aws.amazon.com/ses/latest/dg/mail-from.html)
- [DMARC with Amazon SES](https://docs.aws.amazon.com/ses/latest/dg/send-email-authentication-dmarc.html)
