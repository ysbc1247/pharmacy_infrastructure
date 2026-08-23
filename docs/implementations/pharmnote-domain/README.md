# `pharm-note.com` DNS and TLS rollout

Status: the apex/API rollout was registered, applied, deployed, and independently verified on 2026-08-23 (Asia/Seoul). The additive `dapharm.pharm-note.com` company hostname is configured and locally tested but has not been applied or deployed. Email hosting and mail DNS records were intentionally excluded.

## Outcome

The canonical public web URL is `https://pharm-note.com`, the configured company entry point is `https://dapharm.pharm-note.com`, and the backend URL is `https://api.pharm-note.com`. Both web hostnames map to the same Amplify `main` branch. The frontend resolves the Dapharm hostname to the existing internal `demo` workspace, avoiding a backend tenant rename. The existing architecture remains API Gateway HTTP API → private VPC Link → Cloud Map → ECS Fargate. This change did not add an ALB, public ECS port, public RDS endpoint, or another always-on compute service.

Route 53 and ACM responsibilities are split deliberately:

- Route 53 Domains is the registrar and renewal authority for `pharm-note.com`.
- Route 53 automatically creates and delegates a public hosted zone when the domain is registered.
- Terraform reuses that hosted zone and manages DNS records and service associations.
- ACM issues a non-exportable public certificate for the Amplify apex plus Dapharm subject alternative name in `us-east-1`, and a separate certificate for the Regional API Gateway domain in `ap-northeast-2`.

The non-refundable registration purchase and registrant contact data remain outside this Terraform stack. This avoids committing personal data or persisting it in the prototype state and prevents routine infrastructure destroy operations from owning the domain-registration lifecycle. See [Route 53 domain registration](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/domain-register.html), [API Gateway Regional custom domains](https://docs.aws.amazon.com/apigateway/latest/developerguide/apigateway-regional-api-custom-domain-create.html), and [Amplify custom certificates](https://docs.aws.amazon.com/amplify/latest/userguide/using-certificates.html).

## Registration and live AWS evidence

The live AWS checks in account `876340401311` found:

- Route 53 Domains registration operation `bc7cff50-05b3-471a-a61f-090bd612fc6b` completed successfully;
- auto-renew is enabled and the recorded expiry is 2027-08-23 09:38:58 Asia/Seoul;
- the registration-created public hosted zone is `Z04499632K1VT0S8NJYB3`;
- both ACM certificates are `ISSUED`;
- the API Gateway custom domain is `AVAILABLE` with TLS 1.2 and dual-stack routing;
- the Amplify domain association is `AVAILABLE`;
- the hosted zone contains no MX or TXT records, so no mailbox, SPF, DKIM, or DMARC configuration was added.

The live Route 53 Domains price at registration time was $16 for one year and $16 for annual renewal before tax. Registration and renewal are non-refundable and remain outside Terraform.

### Dapharm hostname extension

Source inspection and DNS checks on 2026-08-23 established that `demo` was only the seeded backend workspace key and that `dapharm.pharm-note.com` did not resolve. The reviewed extension therefore keeps `demo` internal and adds the public hostname explicitly:

- `tenant_frontend_subdomain = "dapharm"` adds `dapharm.pharm-note.com` as a subject alternative name on the Amplify certificate;
- a second DNS validation record covers that exact name;
- the existing Amplify domain association maps both the empty apex prefix and `dapharm` to `main`;
- API Gateway and backend CORS allow the managed Amplify origin, the apex, and `https://dapharm.pharm-note.com`;
- `tenant_frontend_url` exposes the company URL without changing the canonical `frontend_url` used by the deployment probe.

The explicit empty `tenant_frontend_subdomain` path preserves the prior apex-only custom-domain configuration. The explicit empty `domain_name` path still removes all public Route 53 and ACM resources. No AWS apply or application deployment was performed for this extension, so the new hostname must not be reported as live until the reviewed plan, apply, backend deployment, frontend deployment, DNS/TLS probe, nested-route probe, and CORS preflight all succeed.

## Terraform plan and apply evidence

The intended PharmNote AWS account contains the existing Amplify app and API Gateway HTTP API. A refreshed baseline Terraform plan against the remote prototype state returned `No changes` before domain activation.

The pre-registration default plan for `pharm-note.com`, with `route53_zone_id` still empty, returned:

```text
Plan: 13 to add, 1 to change, 1 to destroy.
```

That pre-registration review plan was not applied. After registration, `route53_zone_id` was set to `Z04499632K1VT0S8NJYB3` in both infrastructure GitHub environments. The fresh plan reused the existing zone and returned:

```text
Plan: 12 to add, 1 to change, 1 to destroy.
```

The approved [Terraform Apply run 32608910465](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/32608910465) completed successfully. A refreshed post-apply plan returned `No changes. Your infrastructure matches the configuration.` The reviewed plan and the resulting zone both contained zero MX/TXT mail records.

The `destroy` is the old immutable ECS task-definition revision paired with its replacement; the ECS service itself is not replaced or updated by this plan. No database, EFS file system, VPC, subnet, security group, Cloud Map service, API integration, or Amplify app/branch is replaced.

### Applied resources

- the registration-created public Route 53 hosted zone, imported into the dependency graph through `route53_zone_id` without creating a duplicate;
- a DNS-validated ACM certificate for `pharm-note.com` in `us-east-1`, its validation record, and its certificate-validation resource;
- an Amplify domain association mapping the empty prefix—the zone apex—to the existing `main` branch;
- a DNS-validated ACM certificate for `api.pharm-note.com` in `ap-northeast-2`, its validation record, and its certificate-validation resource;
- an API Gateway Regional dual-stack custom domain, `$default` stage mapping, and Route 53 A/AAAA aliases;
- a new ECS task-definition revision whose only intentional application setting change is adding `https://pharm-note.com` to `CORS_ALLOWED_ORIGINS` while retaining the managed Amplify origin.

### In-place update

The existing API Gateway HTTP API adds `https://pharm-note.com` to CORS and retains the managed Amplify origin. This additive migration policy prevents the existing web URL from being broken before DNS and certificates become usable.

### Output values

- `frontend_url` → `https://pharm-note.com`;
- `tenant_frontend_url` → `https://dapharm.pharm-note.com` when the company hostname is enabled;
- `backend_base_url` and `mobile_api_base_url` → `https://api.pharm-note.com`;
- `backend_health_url` → `https://api.pharm-note.com/actuator/health/readiness`;
- hosted-zone ID/name-server and frontend/API certificate ARN outputs.

## Annual fixed cost

| Item | Fixed cost | Notes |
| --- | ---: | --- |
| Route 53 Domains `.com` registration/renewal | $16/year before tax | Live account price checked 2026-08-23; non-refundable |
| Route 53 public hosted zone | $0.50/month = $6/year before tax | Automatically created during registration and then reused by Terraform |
| ACM certificate for `pharm-note.com` | $0 | Non-exportable certificate used by Amplify |
| ACM certificate for `api.pharm-note.com` | $0 | Non-exportable certificate used by API Gateway |
| `api.pharm-note.com` subdomain/API custom domain | $0 additional fixed cost | No separate registration or hosted zone |
| `dapharm.pharm-note.com` Amplify hostname and certificate SAN | $0 additional fixed cost | Uses the existing registration, hosted zone, Amplify app/branch, and non-exportable certificate |

The fixed total is **$22/year before tax**. At the 2026-08-21 KB base rate of ₩1,387.90/USD, that is approximately **₩30,534 before AWS tax and card spread**. If 10% Korean VAT applies to the AWS charges, the illustration becomes approximately **₩33,587/year**.

The `api.pharm-note.com` A/AAAA records are aliases to API Gateway, and Amplify owns the web-hostname routing. Neither subdomain adds registration, hosted-zone, certificate, or custom-domain fixed cost. API Gateway requests, CloudWatch logs, Amplify storage/transfer, and unmatched/non-alias DNS queries remain usage-based. See [Route 53 pricing](https://aws.amazon.com/route53/pricing/), [ACM pricing](https://aws.amazon.com/certificate-manager/pricing/), and [Amplify pricing](https://aws.amazon.com/amplify/pricing/).

A mailbox such as `ystc1247@pharm-note.com` remains possible, but mailbox hosting is a separate service. This rollout intentionally created no MX, SPF, DKIM, or DMARC records; email therefore remains disabled unless a provider is selected in a separate reviewed change.

## Applied sequence and runtime verification

1. Route 53 Domains registered `pharm-note.com`, enabled auto-renew, and created hosted zone `Z04499632K1VT0S8NJYB3`.
2. The final Terraform plan reused that zone and the approved apply completed successfully.
3. ACM issued the apex certificate in `us-east-1` and the API certificate in `ap-northeast-2`.
4. `https://api.pharm-note.com/actuator/health/readiness` returned HTTP 200 with certificate verification result `0`.
5. [Backend deployment run 32609142704](https://github.com/ysbc1247/pharmacy_backend/actions/runs/32609142704) passed tests, deployed ECS task-definition revision `46`, reached one desired/one running task, and verified public readiness.
6. A browser-style preflight from `https://pharm-note.com` returned HTTP 200 with `Access-Control-Allow-Origin: https://pharm-note.com`.
7. [Frontend deployment run 32609652902](https://github.com/ysbc1247/pharmacy_frontend/actions/runs/32609652902) passed dependency audit, lint, tests, build, Amplify deployment, and hosted verification.
8. The apex and `/admin/products` both returned HTTPS 200 with identical SPA entry HTML, and the published JavaScript contains `https://api.pharm-note.com` rather than the old API Gateway base URL.

The managed Amplify URL and direct API Gateway endpoint remain available as rollback paths. Mobile was not redeployed as part of this domain-only cutover and can continue using the retained API Gateway endpoint. Email remains out of scope and disabled.

Before activating the Dapharm hostname extension, generate and review a fresh remote-state plan. Expect a replacement of the Amplify certificate to add the SAN, an additional validation record, an in-place Amplify association update, additive API Gateway CORS, and a new immutable ECS task-definition revision for backend CORS. Treat any unrelated replacement as a blocker. After an explicitly authorized apply, deploy backend and frontend, then verify `https://dapharm.pharm-note.com/`, a nested SPA route, the published API base URL, and an API preflight with `Origin: https://dapharm.pharm-note.com` before declaring the company hostname live.
