# `pharm-note.com` DNS and TLS plan

Status: planned and validated read-only on 2026-08-23 (Asia/Seoul). No domain registration, hosted zone, certificate, DNS record, custom domain, or Terraform apply was performed.

## Outcome

The public web URL is planned as `https://pharm-note.com`; the backend URL is planned as `https://api.pharm-note.com`. The existing architecture remains API Gateway HTTP API → private VPC Link → Cloud Map → ECS Fargate. This change does not add an ALB, public ECS port, public RDS endpoint, or another always-on compute service.

Route 53 and ACM responsibilities are split deliberately:

- Route 53 Domains is the intended registrar and renewal authority for `pharm-note.com`.
- Route 53 automatically creates and delegates a public hosted zone when the domain is registered.
- Terraform reuses that hosted zone and manages DNS records and service associations.
- ACM issues non-exportable public certificates for the Amplify apex in `us-east-1` and the Regional API Gateway domain in `ap-northeast-2`.

The non-refundable registration purchase and registrant contact data remain outside this Terraform stack. This avoids committing personal data or persisting it in the prototype state and prevents routine infrastructure destroy operations from owning the domain-registration lifecycle. See [Route 53 domain registration](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/domain-register.html), [API Gateway Regional custom domains](https://docs.aws.amazon.com/apigateway/latest/developerguide/apigateway-regional-api-custom-domain-create.html), and [Amplify custom certificates](https://docs.aws.amazon.com/amplify/latest/userguide/using-certificates.html).

## Availability finding

The live AWS checks in account `876340401311` found:

- Route 53 Domains returned `AVAILABLE` for `pharm-note.com` on 2026-08-23;
- the live Route 53 Domains price was $16 for one-year registration and $16 for annual renewal;
- no `pharm-note.com` registration or hosted zone existed in the account;
- neither `pharm-note.com` nor `api.pharm-note.com` had an ACM certificate;
- no `api.pharm-note.com` API Gateway custom domain existed.

Availability is not a reservation. It can change until the purchase succeeds. Domain registration and renewal are non-refundable, so recheck the exact spelling and live availability immediately before an authorized purchase.

## Read-only Terraform evidence

The intended PharmNote AWS account contains the existing Amplify app and API Gateway HTTP API. A refreshed baseline Terraform plan against the remote prototype state returned `No changes` before domain activation.

The pre-registration default plan for `pharm-note.com`, with `route53_zone_id` still empty, returned:

```text
Plan: 13 to add, 1 to change, 1 to destroy.
```

This is a review plan, not the plan to apply. Route 53 registration will create the authoritative hosted zone automatically. After registration, set `route53_zone_id` to that zone and generate a fresh plan so Terraform reuses it rather than creating a duplicate.

The `destroy` is the old immutable ECS task-definition revision paired with its replacement; the ECS service itself is not replaced or updated by this plan. No database, EFS file system, VPC, subnet, security group, Cloud Map service, API integration, or Amplify app/branch is replaced.

### Planned resources

- one protected public Route 53 hosted zone in the pre-registration review plan; this creation disappears from the final plan when `route53_zone_id` points to the registration-created zone;
- a DNS-validated ACM certificate for `pharm-note.com` in `us-east-1`, its validation record, and its certificate-validation resource;
- an Amplify domain association mapping the empty prefix—the zone apex—to the existing `main` branch;
- a DNS-validated ACM certificate for `api.pharm-note.com` in `ap-northeast-2`, its validation record, and its certificate-validation resource;
- an API Gateway Regional dual-stack custom domain, `$default` stage mapping, and Route 53 A/AAAA aliases;
- a new ECS task-definition revision whose only intentional application setting change is adding `https://pharm-note.com` to `CORS_ALLOWED_ORIGINS` while retaining the managed Amplify origin.

### In-place update

The existing API Gateway HTTP API adds `https://pharm-note.com` to CORS and retains the managed Amplify origin. This additive migration policy prevents the existing web URL from being broken before DNS and certificates become usable.

### Output changes

- `frontend_url` → `https://pharm-note.com`;
- `backend_base_url` and `mobile_api_base_url` → `https://api.pharm-note.com`;
- `backend_health_url` → `https://api.pharm-note.com/actuator/health/readiness`;
- hosted-zone ID/name-server and frontend/API certificate ARN outputs.

## Annual fixed cost

| Item | Planned fixed cost | Notes |
| --- | ---: | --- |
| Route 53 Domains `.com` registration/renewal | $16/year before tax | Live account price checked 2026-08-23; non-refundable |
| Route 53 public hosted zone | $0.50/month = $6/year before tax | Automatically created during registration and then reused by Terraform |
| ACM certificate for `pharm-note.com` | $0 | Non-exportable certificate used by Amplify |
| ACM certificate for `api.pharm-note.com` | $0 | Non-exportable certificate used by API Gateway |
| `api.pharm-note.com` subdomain/API custom domain | $0 additional fixed cost | No separate registration or hosted zone |

The fixed total is **$22/year before tax**. At the 2026-08-21 KB base rate of ₩1,387.90/USD, that is approximately **₩30,534 before AWS tax and card spread**. If 10% Korean VAT applies to the AWS charges, the illustration becomes approximately **₩33,587/year**.

The `api.pharm-note.com` A/AAAA records are aliases to API Gateway, so matching Route 53 alias queries carry no DNS query charge. API Gateway requests, CloudWatch logs, data transfer, and unmatched/non-alias DNS queries remain usage-based; the subdomain does not remove or duplicate those existing charges. See [Route 53 pricing](https://aws.amazon.com/route53/pricing/) and [ACM pricing](https://aws.amazon.com/certificate-manager/pricing/).

A mailbox such as `ystc1247@pharm-note.com` is possible after registration, but mailbox hosting is a separate service. Its provider-specific MX, SPF, DKIM, and DMARC records can coexist in this Route 53 zone and should be added in a separate reviewed change after the provider is selected.

## Apply boundary and future sequence

Do not apply the saved pre-registration plan because it would create a hosted zone that the subsequent Route 53 registration would duplicate.

After separate purchase and apply authorizations:

1. Recheck that `pharm-note.com` is `AVAILABLE` and the live registration price remains acceptable.
2. Register exactly `pharm-note.com` for one year through Route 53 Domains in account `876340401311`, with privacy protection and auto-renew enabled, using operator-supplied registrant contact data.
3. Wait for registration success and record the automatically created hosted-zone ID. Do not create another zone manually.
4. Set `route53_zone_id` to that existing zone in both infrastructure GitHub environments.
5. Generate a fresh complete remote-state plan; never reuse the pre-registration plan.
6. Verify that the zone is reused and that the only replacement is the expected ECS task-definition revision.
7. Apply certificates, DNS validation, Amplify/API associations, aliases, CORS, and the task-definition revision.
8. Deploy backend, frontend, and then mobile configuration from the new Terraform URL outputs; verify both custom URLs and both retained managed rollback paths.

Domain registration, Terraform apply, application-environment updates, email records, and application deployments all remain unapplied operator actions.
