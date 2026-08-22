# `pharmnote.kr` DNS and TLS plan

Status: planned and validated read-only on 2026-08-23 (Asia/Seoul). No domain renewal, hosted zone, certificate, DNS record, custom domain, or Terraform apply was performed.

## Outcome

The public web URL is planned as `https://pharmnote.kr`; the backend URL is planned as `https://api.pharmnote.kr`. The existing architecture remains API Gateway HTTP API → private VPC Link → Cloud Map → ECS Fargate. This change does not add an ALB, public ECS port, public RDS endpoint, or another always-on compute service.

The `.kr` registration and AWS DNS/TLS responsibilities are intentionally split:

- Gabia remains the registrar and renewal authority because Amazon Route 53 Domains does not support `.kr` registration or transfer.
- Route 53 becomes the authoritative DNS service after the registrar delegates the Terraform-created hosted-zone name servers.
- ACM issues non-exportable public certificates for the Amplify apex in `us-east-1` and the Regional API Gateway domain in `ap-northeast-2`.

AWS explicitly permits Route 53 DNS for any TLD even when Route 53 Domains cannot register that TLD. See [supported Route 53 registration TLDs](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/registrar-tld-list.html), [API Gateway Regional custom domains](https://docs.aws.amazon.com/apigateway/latest/developerguide/apigateway-regional-api-custom-domain-create.html), and [Amplify custom certificates](https://docs.aws.amazon.com/amplify/latest/userguide/using-certificates.html).

## Availability and renewal finding

The live checks did not find an unregistered name:

- AWS Route 53 Domains returned `UnsupportedTLD` for `.kr`; it cannot determine or sell `pharmnote.kr`.
- KRNIC WHOIS showed that `pharmnote.kr` is already registered at Gabia, expired on 2026-08-17, and is suspended in the renewal holding period.
- Gabia's published `.kr` policy allows renewal through expiration plus 30 days and deletion on day 31. Based on the observed expiry, that implies renewal through 2026-09-16 and deletion on 2026-09-17; the authenticated Gabia control panel is the final authority.

Renewal is therefore urgent and must occur at Gabia before any AWS domain apply. The registrar identity and WHOIS contact details are deliberately not copied into this repository.

## Read-only AWS and Terraform evidence

The intended PharmNote AWS account contained the existing Amplify app and API Gateway HTTP API but no `pharmnote.kr` Route 53 hosted zone, ACM certificate, or API Gateway custom domain. A refreshed baseline Terraform plan against the remote prototype state returned `No changes` before domain activation.

The default `pharmnote.kr` plan returned:

```text
Plan: 13 to add, 1 to change, 1 to destroy.
```

The `destroy` is the old immutable ECS task-definition revision paired with its replacement; the ECS service itself is not replaced or updated by this plan. No database, EFS file system, VPC, subnet, security group, Cloud Map service, API integration, or Amplify app/branch is replaced.

### Created resources

- one protected public Route 53 hosted zone for `pharmnote.kr`;
- a DNS-validated ACM certificate for `pharmnote.kr` in `us-east-1`, its validation record, and its certificate-validation resource;
- an Amplify domain association mapping the empty prefix—the zone apex—to the existing `main` branch;
- a DNS-validated ACM certificate for `api.pharmnote.kr` in `ap-northeast-2`, its validation record, and its certificate-validation resource;
- an API Gateway Regional dual-stack custom domain, `$default` stage mapping, and Route 53 A/AAAA aliases;
- a new ECS task-definition revision whose only intentional application setting change is adding `https://pharmnote.kr` to `CORS_ALLOWED_ORIGINS` while retaining the managed Amplify origin.

### In-place update

The existing API Gateway HTTP API adds `https://pharmnote.kr` to CORS and retains the managed Amplify origin. This additive migration policy prevents the existing web URL from being broken before DNS and certificates become usable.

### Output changes

- `frontend_url` → `https://pharmnote.kr`;
- `backend_base_url` and `mobile_api_base_url` → `https://api.pharmnote.kr`;
- `backend_health_url` → `https://api.pharmnote.kr/actuator/health/readiness`;
- new hosted-zone ID/name-server and frontend/API certificate ARN outputs.

## Annual fixed cost

| Item | Planned fixed cost | Notes |
| --- | ---: | --- |
| Existing `.kr` registration at Gabia | ₩23,100/year including VAT | Public standard price checked 2026-08-23; authenticated renewal checkout is final |
| Route 53 public hosted zone | $0.50/month = $6/year before tax | First 25 hosted zones |
| ACM certificate for `pharmnote.kr` | $0 | Non-exportable certificate used by Amplify |
| ACM certificate for `api.pharmnote.kr` | $0 | Non-exportable certificate used by API Gateway |
| `api.pharmnote.kr` subdomain/API custom domain | $0 additional fixed cost | No separate registration or hosted zone |

The exact mixed-currency fixed total is **₩23,100 + $6 per year**. At the 2026-08-21 KB base rate of ₩1,387.90/USD, that is approximately **₩31,427 before AWS tax and card spread**. If 10% Korean VAT is added to the AWS hosted-zone charge, the illustration becomes approximately **₩32,260/year**.

The `api.pharmnote.kr` A/AAAA records are aliases to API Gateway, so matching Route 53 alias queries carry no DNS query charge. API Gateway requests, CloudWatch logs, data transfer, and unmatched/non-alias DNS queries remain usage-based; the subdomain does not remove or duplicate those existing charges. See [Route 53 pricing](https://aws.amazon.com/route53/pricing/) and [ACM pricing](https://aws.amazon.com/certificate-manager/pricing/).

## Apply boundary and future sequence

Do not apply the complete saved plan while Gabia still serves the old name servers. ACM validation records in the new Route 53 zone are not authoritative until delegation, so certificate validation would wait and fail.

After a separate apply authorization:

1. Renew `pharmnote.kr` at Gabia and confirm active WHOIS/DNS status.
2. Generate a fresh complete remote-state plan and recheck that the only replacement is the expected ECS task-definition revision.
3. Apply only the Terraform-managed Route 53 zone as the delegation bootstrap.
4. Replace the Gabia name servers with the four `route53_name_servers` output values.
5. Wait for public NS propagation and verify all four servers.
6. Generate another fresh complete plan; never reuse the pre-delegation plan.
7. Apply certificates, DNS validation, Amplify/API associations, aliases, CORS, and the task-definition revision.
8. Deploy backend, frontend, and then mobile configuration from the new Terraform URL outputs; verify both custom URLs and both retained managed rollback paths.

Domain renewal, registrar nameserver changes, Terraform apply, application-environment updates, and application deployments all remain unapplied operator actions.
