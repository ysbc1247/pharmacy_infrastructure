# PharmNote infrastructure cost ledger

## Current decision — UAT retired, main 0.5 vCPU / 2 GiB

On 2026-10-11 the owner replaced the shared-task resize proposal with permanent UAT retirement. One main-only task retains 2 GiB, so the compute estimate stays **$24.455/month at 730 hours**, **+$3.7303/month** versus the previously deployed 1 GiB task. No separate UAT compute runs; retained storage and static hosting remain metered. See [retirement and live evidence](../../implementations/uat-retirement/README.md). Earlier shared-runtime assumptions below are historical.

[한국어](README.ko.md)

Current approved change (2026-10-11): shared mode requests 0.5 vCPU/2 GiB with one running task and one public IPv4. At refreshed Seoul Linux/x86 rates, compute is $24.46/month, up $3.73 for 730 hours. Deployment verification belongs in the shared-task runbook; historical 1 GiB totals below remain dated estimates. See the [memory increase calculation](#shared-task-memory-increase--2026-10-11).

Historical shared-UAT observation (2026-10-10 19:11 KST): one existing 0.5-vCPU/1-GiB Fargate task and one public IPv4 served both APIs. The standalone UAT service remained at zero. No new RDS, load balancer, NAT, paid secret or running task was added. See [historical live evidence](../../implementations/uat-shared-task/README.md#live-verification--2026-10-10-1911-kst).

Historical baseline (2026-08-23): configuration estimate with the `pharm-note.com` apex/API DNS/TLS path applied and observed on 2026-08-23, plus a cost-neutral `dapharm.pharm-note.com` extension configured but not yet applied; this is not an invoice and Cost Explorer was not queried.

This ledger is the cost companion to the [prototype architecture](../../architecture/prototype-platform/README.md). It records the cost implied by the committed Terraform, not a promise about an AWS invoice. Actual charges depend on runtime count, stored bytes, requests, data transfer, discounts, credits, taxes, and resources created outside this repository.

## Estimate basis

| Item | Recorded value |
| --- | --- |
| Price verification date | Core AWS rates 2026-08-13; Route 53 Domains `.com`, Route 53 DNS, ACM, and exchange-rate evidence rechecked 2026-08-23, Asia/Seoul |
| Terraform baseline | The approved domain apply used the registration-created hosted zone and a post-apply refresh returned no changes; PR #50/#51 carry the still-unmerged base domain stack, and the Dapharm extension continues from its tip |
| Primary region | Asia Pacific (Seoul), `ap-northeast-2` |
| Secondary certificate region | US East (N. Virginia), `us-east-1` |
| Currency | AWS USD list price before tax |
| Monthly convention | 730 hours; storage services use their published GB-month unit |
| Discounts | None: no Free Tier, credits, Savings Plans, Reserved Instances, or private pricing |
| Tax and exchange rate | Excluded. If Korean VAT applies, use `USD subtotal × invoice exchange rate × 1.10` |
| Price evidence | AWS Price List API/service pricing, Route 53 Domains live availability/price APIs, and the latest available 2026-08-21 KB base exchange rate |
| Live evidence | Registration is successful with auto-renew enabled; hosted zone `Z04499632K1VT0S8NJYB3`, two issued ACM certificates, an available API custom domain, an available Amplify association, and one running ECS task were observed. Cost Explorer was not queried |

The Terraform defaults that drive this estimate are:

- RDS PostgreSQL `db.t4g.micro`, Single-AZ, 20 GiB gp3, seven-day backups, storage autoscaling up to 50 GiB;
- one ECS task definition with 0.5 vCPU and 1 GiB memory; Terraform initially sets desired count to `0`, while the backend deployment raises it to `1`;
- one public IPv4 address per running Fargate task;
- one EFS file system with Standard-to-IA transition after 30 days and automatic backups;
- two CloudWatch log groups with 14-day retention;
- one secret, one ECR repository retaining at most 20 images, and one Amplify static web app;
- one S3 state bucket encrypted by one automatically rotating customer-managed KMS key;
- one Cloud Map private DNS namespace;
- `pharm-note.com` and configured `dapharm.pharm-note.com` on the same Amplify branch, plus `api.pharm-note.com` at API Gateway, backed by one Route 53 Domains registration, one public Route 53 hosted zone, and two non-exportable ACM certificates.

## Monthly scenario summary

These totals include fixed or capacity-based charges that can be calculated without traffic or byte counts. The variable formulas in the next section must be added.

| Scenario | RDS | KMS | Secret | DNS zones | Fargate | Public IPv4 | Cloud Map task | Estimated monthly subtotal |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Not applied | $0.00 | $0.00 | $0.00 | $0.00 | $0.00 | $0.00 | $0.00 | **$0.00** |
| Explicit no-domain fallback, backend stopped | $20.87 | $1.00 | $0.40 | $0.50 | $0.00 | $0.00 | $0.00 | **$22.77** |
| Explicit no-domain fallback, one task running 24/7 | $20.87 | $1.00 | $0.40 | $0.50 | $20.72 | $3.65 | $0.10 | **$47.24** |
| Configured `pharm-note.com`, backend stopped | $20.87 | $1.00 | $0.40 | $1.00 | $0.00 | $0.00 | $0.00 | **$23.27** |
| Configured `pharm-note.com`, one task running 24/7 | $20.87 | $1.00 | $0.40 | $1.00 | $20.72 | $3.65 | $0.10 | **$47.74** |

The observed runtime is the one-task scenario. Its capacity subtotal is **$47.74/month**; adding the $16 annual registration as a monthly allocation adds **$1.33/month**, for an effective **$49.07/month** before traffic, logs, EFS/S3/ECR storage, backups, tax, exchange spread, or credits. The $6 annual public-zone cost is already included in the $47.74 subtotal and must not be added again.

Important lifecycle adjustments:

- Route 53 Domains registration succeeded on 2026-08-23 at **$16/year before tax**; auto-renew is enabled, the recorded expiry is 2027-08-23, and the live renewal price was also $16/year. Registration and renewal are non-refundable.
- The public Route 53 hosted zone is **$0.50/month = $6.00/year before tax**. Domain-specific fixed cost is therefore **$22.00/year before tax**, while both ACM certificates and the `api` and `dapharm` subdomains add $0 fixed cost. At the 2026-08-21 KB base rate of ₩1,387.90/USD, that is about ₩30,534 before AWS VAT or card spread.
- `enable_key_rotation = true` makes the state KMS key approximately $2/month after its first rotation and $3/month after its second rotation; the rotation surcharge is capped after that. Add $1 and then $2 to every applied scenario as those dates pass.
- The active-task total assumes exactly one task for all 730 hours. Deployments, replacements, and partial-month runtime make the invoice differ.
- An existing public hosted zone has $0 marginal creation cost in this stack, but its $0.50 account-level charge still exists and should be allocated if the zone is dedicated to PharmNote.

## Detailed service ledger

### RDS PostgreSQL

Current configuration: [`database.tf`](../../../environments/prototype/database.tf) and [`variables.tf`](../../../environments/prototype/variables.tf).

| Cost driver | Seoul unit price | Current quantity | Current monthly estimate |
| --- | ---: | ---: | ---: |
| `db.t4g.micro`, Single-AZ PostgreSQL | $0.025 per DB hour | 730 hours | $18.25 |
| gp3 provisioned storage | $0.131 per GiB-month | 20 GiB | $2.62 |
| Automated backup storage | Included up to 100% of provisioned DB storage while the instance is active | Within allowance assumed | $0.00 |
| Excess automated backup and retained snapshot storage | $0.095 per GiB-month | Usage dependent | `excess backup GiB × $0.095` |
| Baseline gp3 IOPS/throughput | Included; no explicit `iops` or `storage_throughput` is configured | — | $0.00 |

Current RDS subtotal: **$20.87/month** before excess backups, snapshots, data transfer, Performance Insights retention, or Extended Support.

#### Instance-class and availability upgrade table

Every row assumes 730 hours and 20 GiB gp3. “Delta” is relative to the current $20.87 Single-AZ `db.t4g.micro` configuration.

| Topology | Instance class | Compute/hour | Compute/month | Storage/month | Total/month | Delta/month |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Single-AZ | `db.t4g.micro` | $0.025 | $18.25 | $2.62 | **$20.87** | — |
| Single-AZ | `db.t4g.small` | $0.051 | $37.23 | $2.62 | **$39.85** | +$18.98 |
| Single-AZ | `db.t4g.medium` | $0.102 | $74.46 | $2.62 | **$77.08** | +$56.21 |
| Single-AZ | `db.t4g.large` | $0.203 | $148.19 | $2.62 | **$150.81** | +$129.94 |
| Multi-AZ | `db.t4g.micro` | $0.051 | $37.23 | $5.24 | **$42.47** | +$21.60 |
| Multi-AZ | `db.t4g.small` | $0.102 | $74.46 | $5.24 | **$79.70** | +$58.83 |
| Multi-AZ | `db.t4g.medium` | $0.203 | $148.19 | $5.24 | **$153.43** | +$132.56 |
| Multi-AZ | `db.t4g.large` | $0.406 | $296.38 | $5.24 | **$301.62** | +$280.75 |

Do not copy a row into an approval without refreshing its price. A Graviton class change, Multi-AZ DB cluster, Reserved Instance, or different engine has a different SKU.

#### Storage growth and persistence

| Allocated gp3 storage | Single-AZ monthly storage | Change from 20 GiB |
| ---: | ---: | ---: |
| 20 GiB | $2.62 | — |
| 50 GiB, current autoscaling ceiling | $6.55 | +$3.93 |
| 100 GiB | $13.10 | +$10.48 |

Raising only `max_allocated_storage` does not charge for the ceiling. When autoscaling increases `allocated_storage`, the larger allocation is billed and RDS storage cannot be reduced in place. Record the observed allocation after apply. A final snapshot remains billable at $0.095/GiB-month after database deletion. Also record any major-engine version: leaving a database on an out-of-standard-support major version can add RDS Extended Support vCPU-hour charges even when Terraform capacity is unchanged.

### ECS Fargate, public IPv4, and Cloud Map

Current configuration: [`ecs.tf`](../../../environments/prototype/ecs.tf) and [`service_discovery.tf`](../../../environments/prototype/service_discovery.tf).

The task uses the default Linux/x86 Fargate platform:

```text
Per-task compute/hour = (0.5 vCPU × $0.04656) + (1 GiB × $0.00511) = $0.02839
Per-task compute/month = $0.02839 × 730 = $20.72
Per-task public IPv4/month = $0.005 × 730 = $3.65
Per registered Cloud Map task/month = $0.10
Per always-on task/month = $24.47 before logs, requests, and transfer
```

| Desired count running for the full month | Fargate | Public IPv4 | Cloud Map resources | Fixed task subtotal |
| ---: | ---: | ---: | ---: | ---: |
| 0 | $0.00 | $0.00 | $0.00 | **$0.00** |
| 1 | $20.72 | $3.65 | $0.10 | **$24.47** |
| 2 | $41.45 | $7.30 | $0.20 | **$48.95** |
| 3 | $62.17 | $10.95 | $0.30 | **$73.32** |

Fargate includes 20 GiB of ephemeral storage; the task does not configure extra ephemeral storage. ECS desired count and task definition are ignored by Terraform lifecycle because deployment owns them, so the AWS runtime must be inspected even when `terraform plan` shows no cost change. Cloud Map API calls are $1.00/million in addition to $0.10 per registered resource-month.

### API Gateway and networking

| Cost driver | Unit price | Example |
| --- | ---: | ---: |
| HTTP API requests, first 300 million/month | $1.23 per million | 1 million = $1.23; 10 million = $12.30 |
| Backend/API internet egress beyond applicable account allowance | $0.126 per GiB for the first 10 TiB tier | 10 GiB = $1.26 before higher tiers |
| Regional/cross-AZ data transfer where AWS marks the path billable | $0.01 per GiB in each billed direction | Inspect ECS/RDS AZ placement before estimating |
| API Gateway VPC Link | No separate fixed hourly line item | $0.00 fixed |

HTTP API request units are payload-sensitive: payloads larger than 512 KB are counted in additional 512 KB increments, so one client call can create more than one billable request. The VPC, subnets, route tables, internet gateway, security groups, and network ACL behavior have no fixed hourly charge. There is deliberately no NAT Gateway, load balancer, interface endpoint, or Elastic IP. Adding any of those requires a new fixed-hourly and data-processing row before merge.

### EFS and AWS Backup

Current configuration: [`storage.tf`](../../../environments/prototype/storage.tf).

| Cost driver | Seoul unit price | Formula/example |
| --- | ---: | ---: |
| EFS Standard storage | $0.33/GiB-month | 10 GiB active data = $3.30 |
| EFS Standard-IA storage after 30 days | $0.0272/GiB-month | 10 GiB cold data = $0.27 |
| IA read or write access | $0.011/GiB transferred | 10 GiB access = $0.11 |
| EFS warm backup storage | $0.055/GiB-month | 10 GiB billable backup data = $0.55 |
| Bursting throughput | No provisioned-throughput charge | $0.00 fixed |

The lifecycle transition does not make the first 30 days free. Small-file rounding, file churn, incremental backup blocks, retention, and restore activity can make billed bytes differ from logical file size. Two mount targets and the access point have no standalone hourly charge.

### Amplify Hosting

Current configuration: [`amplify.tf`](../../../environments/prototype/amplify.tf).

| Cost driver | Seoul unit price | Current behavior |
| --- | ---: | --- |
| Stored deployment artifacts | $0.023/GiB-month | Usage dependent |
| Static data served | $0.15/GiB | 1 GiB = $0.15; 10 GiB = $1.50; 100 GiB = $15.00 |
| Standard build minutes | $0.01/minute | Expected $0 because auto-build is disabled and GitHub uploads `dist` |
| Hosting compute requests/duration | Not applicable to the static Vite app | $0.00 under current architecture |

If Amplify repository builds, SSR, WAF, or additional branches are enabled, add their SKUs. Domain association itself has no separate charge; its public hosted zone and certificate treatment are recorded below.

### ECR

Current configuration: [`ecr.tf`](../../../environments/prototype/ecr.tf).

Private image storage is **$0.10/GiB-month**. The lifecycle rule retains at most 20 images, but storage depends on compressed layer sharing and image size. Examples: 20 distinct 300 MiB images are at most about 5.86 GiB, or **$0.59/month** before layer deduplication; 20 distinct 500 MiB images are at most about 9.77 GiB, or **$0.98/month**. Same-region pulls by ECS do not add ECR internet egress. Basic scan-on-push is configured; enhanced Amazon Inspector scanning is not.

### CloudWatch Logs

Current configuration: [`ecs.tf`](../../../environments/prototype/ecs.tf) and [`api_gateway.tf`](../../../environments/prototype/api_gateway.tf).

| Cost driver | Seoul unit price | Example with steady monthly ingestion |
| --- | ---: | ---: |
| Standard log ingestion | $0.76/GiB | 1 GiB = $0.76 |
| Standard log storage | $0.0314/GiB-month | 14-day average for 1 GiB/month ≈ $0.01 |
| Logs Insights scan | $0.0076/GiB scanned | 100 GiB scanned = $0.76 |

With 14-day retention, an approximate steady-state formula is `monthly ingested GiB × ($0.76 + 14/30 × $0.0314)`, or about **$0.775 per GiB ingested** before Logs Insights. Retention reduces stored-byte cost, not ingestion cost. API access logging creates one record per request and backend verbosity can dominate this line.

### Secrets Manager

One secret costs **$0.40/month**. API calls cost **$0.05 per 10,000 calls**. All four application values are JSON keys in the same secret, so they do not create four fixed secret charges. A new secret, cross-region replica, or rotation Lambda requires a separate row.

### Terraform state: S3 and KMS

Current configuration: [`bootstrap/main.tf`](../../../bootstrap/main.tf).

| Cost driver | Seoul unit price | Current estimate |
| --- | ---: | ---: |
| S3 Standard, first 50 TiB | $0.025/GiB-month | Usually less than $0.01 for state, but version history accumulates |
| S3 PUT/COPY/POST/LIST | $0.0045/1,000 | Usage dependent |
| S3 GET and other Tier-2 requests | $0.0035/10,000 | Usage dependent |
| Customer-managed KMS key before rotation | $1.00/month | $1.00 |
| First key rotation | Additional $1.00/month | Key becomes $2.00/month |
| Second and later rotations | One more $1.00/month, then capped | Key becomes $3.00/month maximum |
| Symmetric KMS API calls | $0.03/10,000 | S3 Bucket Keys reduce request volume |

S3 versioning is intentional. Old state versions and delete markers must be measured rather than assumed to disappear.

### Route 53, domain registration, and ACM

Current configuration: [`domains.tf`](../../../environments/prototype/domains.tf). The default `domain_name = "pharm-note.com"` creates the public DNS/TLS path; setting it explicitly to empty restores the no-domain fallback.

| Item | Current state | Price and effect |
| --- | --- | --- |
| Cloud Map private hosted zone | Created with the base environment | $0.50/month; private-zone DNS queries have no additional Route 53 query charge |
| `pharm-note.com` public hosted zone | Active as `Z04499632K1VT0S8NJYB3`; Terraform reuses it through `route53_zone_id` | $0.50/month for the first 25 zones; $6/year; not prorated after 12 hours |
| Existing public hosted zone | Reused when `route53_zone_id` is set | $0 marginal stack charge; allocate the existing zone's account cost if dedicated |
| Public standard DNS queries | Domain is active | $0.40/million for the first billion. Matching alias A/AAAA queries to API Gateway and CloudFront are free; unmatched record types and non-alias records remain billable |
| Records over 10,000 in one zone | Not expected | $0.0015 per extra record-month |
| Route 53 Domains `.com` registration/renewal | Registered with auto-renew enabled; lifecycle remains outside Terraform | $16/year before tax for registration and renewal, live API verified 2026-08-23; non-refundable |
| `dapharm.pharm-note.com` Amplify hostname | Configured and locally tested; not yet applied or live-resolved | $0 separate registration, hosted-zone, Amplify-association, or non-exportable ACM certificate fixed cost; normal Amplify transfer and Route 53 usage rules remain |
| `api.pharm-note.com` subdomain and API Gateway custom domain | Active and available | $0 separate registration, hosted-zone, or custom-domain fixed fee; existing API Gateway request, log, transfer, and public-zone charges still apply |
| Frontend ACM certificate in `us-east-1` | Currently issued for `pharm-note.com`; configured replacement adds the exact `dapharm.pharm-note.com` SAN | $0 for the non-exportable public certificate used by Amplify |
| API ACM certificate in Seoul | Issued for `api.pharm-note.com` | $0 for the non-exportable public certificate used by API Gateway |
| Exportable ACM certificate, if enabled later | Not configured | $7 per standard FQDN or $79 per wildcard at issuance and renewal |
| ACM Private CA/private certificates | Not configured | Not $0; add CA operation and certificate charges before enabling |

Route 53 Domains registration, Route 53 DNS hosting, and ACM certificates are three different products. Registering through Route 53 creates and delegates the hosted zone automatically; the final Terraform plan must reuse that zone instead of creating another one. DNS validation records remain so ACM can renew certificates. A failed or pending validation still leaves the hosted zone and registration billable.

### Resources with no direct fixed charge

The following Terraform resources do not add a standalone monthly line under the current design: VPC, subnets, route tables, internet gateway, security groups, IAM users/groups/roles/policies, browser-based AWS local login, GitHub OIDC provider, ECS cluster/service/task definition while no task runs, ECR repository metadata while empty, API Gateway/API mapping while unused, ACM DNS validation resources, Amplify app/branch metadata before storage or transfer, DB subnet group, and EFS mount targets/access point.

“No direct fixed charge” does not mean “cannot cause cost”: these resources can route traffic to metered services or authorize creation of billable capacity.

ECS Exec and its Systems Manager port-forwarding control path add no separate ECS orchestration fee. The writable tunnel sidecar runs inside the existing 0.5-vCPU/1-GiB task allocation, so a tunnel through an already-running task adds no new provisioned resource or task-level capacity charge. If `scripts/rds-tunnel.sh --start-service` raises desired count from `0` to `1`, the existing Fargate vCPU/memory and public IPv4 rates accrue for that task's runtime, subject to Fargate's one-minute minimum; the script restores the previous desired count when the session exits. The tunnel does not create a bastion, NAT Gateway, Client VPN endpoint, or public RDS address.

## What is not included

- VAT, foreign-exchange spread, AWS credits, promotional Free Tier, Savings Plans, Reserved Instances, and enterprise discounts;
- Expo EAS, Apple Developer, Google Play, GitHub Actions, mailbox hosting for `@pharm-note.com`, monitoring outside AWS, and user devices;
- incident-driven snapshots, restores, data exports, cross-region copies, support plans, or resources created manually;
- exact billed usage. Use Cost Explorer or the Cost and Usage Report after deployment.

### Invitation email usage

The SES domain identity, 2048-bit Easy DKIM, custom MAIL FROM settings, IAM policy, and Route 53 authentication records add no fixed monthly resource charge. Invitation delivery is usage-based and does not change the $23.27 idle or $47.74 one-task infrastructure scenarios before email usage.

AWS pricing checked on 2026-08-28 lists the SES Essentials tier for the first 10 million emails at **$0.16 per 1,000 emails** and SES à-la-carte outbound delivery at **$0.10 per 1,000 emails**, with **$0.12 per GB of attachment data**. PharmNote invitations have no configured attachment. The monthly formula is therefore `recipient count / 1,000 × selected SES plan rate`; 1,000 invitations estimate to $0.16 on Essentials or $0.10 à la carte, before tax, credits, and any data-transfer charge. Terraform does not select an SES billing plan, so verify the account/region plan and sending access after apply rather than treating either estimate as an observed bill.

## Mandatory update procedure

Every pull request that changes a billable resource, region, capacity, retention period, scaling rule, deployment count, domain, certificate mode, storage class, backup policy, log volume behavior, or data path must update this English ledger and [the Korean ledger](README.ko.md) in the same commit.

1. Record the effective date, Terraform base commit, region, and whether the value is configured, observed, estimated, or invoiced.
2. Inspect both the Terraform plan and runtime-owned values. At minimum verify RDS class/topology/storage/version, ECS desired/running count and task CPU/memory, public IPs, EFS bytes/storage class/backups, ECR bytes, Amplify bytes/transfer/builds, log ingestion/storage, request counts, hosted zones/domains, certificates, S3 versions, and KMS rotation count.
3. Refresh every affected unit price from the AWS Price List API or the linked official pricing page. Never preserve a stale unit rate merely to keep the table stable.
4. Recalculate the baseline, 24/7 scenario, delta, annual or one-time charge, and tax-excluded status. State all assumptions.
5. Add a row to the change history below. For an apply, add the observed post-apply values; after billing closes, add a separate Cost Explorer/CUR reconciliation instead of overwriting the estimate.
6. Keep Korean and English values identical. Review links and formulas, then run the repository validation commands.

Useful read-only refresh commands:

```bash
# Exact Route 53 registrar price for the selected TLD.
aws route53domains list-prices --region us-east-1 --tld com

# Example: exact Seoul PostgreSQL on-demand SKU.
aws pricing get-products --region us-east-1 \
  --service-code AmazonRDS \
  --filters \
    Type=TERM_MATCH,Field=location,Value='Asia Pacific (Seoul)' \
    Type=TERM_MATCH,Field=databaseEngine,Value=PostgreSQL \
    Type=TERM_MATCH,Field=deploymentOption,Value='Single-AZ' \
    Type=TERM_MATCH,Field=instanceType,Value=db.t4g.micro

# Account-wide reconciliation; choose closed month boundaries and do not commit output.
aws ce get-cost-and-usage \
  --time-period Start=YYYY-MM-01,End=YYYY-MM-01 \
  --granularity MONTHLY \
  --metrics UnblendedCost AmortizedCost \
  --group-by Type=DIMENSION,Key=SERVICE
```

## Change history

Never edit an old row to represent a new architecture. Append a new row and link its commit or pull request.

| Effective date | Evidence state | Change | Monthly estimate or observed charge | Annual/one-time charge | Source |
| --- | --- | --- | ---: | ---: | --- |
| 2026-08-13 | Configured and read-only observed | Initial ledger for committed Terraform; no matching live PharmNote resources found in the inspected AWS CLI context | Exact charge unavailable; $22.77 if applied idle; $47.24 with one 24/7 task, before usage | None active | Terraform at `69094e2`; AWS Price List API checked 2026-08-13; Cost Explorer not queried |
| 2026-08-17 | Configured and read-only observed | Added ECS Exec/Systems Manager private RDS tunnel; live RDS and one running ECS task observed in the intended profile | No separate fixed tunnel charge; existing Fargate/public IPv4 runtime rates apply only when a task must be started | None | `feat/rds-session-tunnel-infrastructure` and `feat/rds-session-tunnel-cli`; AWS ECS, Fargate, and Systems Manager pricing checked 2026-08-17; Cost Explorer not queried |
| 2026-08-17 | Configured correction | Isolated ECS Exec in a writable, non-essential sidecar because AWS does not support it on the read-only backend container | No new task capacity or fixed charge; sidecar shares the existing Fargate allocation | None | `fix/rds-tunnel-sidecar` and `fix/rds-tunnel-task-target`; Cost Explorer not queried |
| 2026-08-17 | Configured access control | Added a dedicated MFA-gated IAM tunnel operator using temporary browser-based AWS CLI login credentials | No direct fixed charge for IAM identity, policies, MFA enforcement, or AWS local login | None | `feat/rds-tunnel-operator-iam` and `docs/rds-tunnel-teammate-onboarding`; Cost Explorer not queried |
| 2026-08-23 | Superseded plan and read-only observation | Proposed `pharmnote.kr` at the Amplify apex and API Gateway; replaced before merge by `pharm-note.com`; no AWS apply | Would have added one $0.50/month public zone | Would have required Gabia `.kr` renewal plus Route 53 DNS | `a66a9ad`; superseded in PR #50 |
| 2026-08-23 | Planned and read-only observed | Configure `pharm-note.com` at the Amplify apex and `api.pharm-note.com` at API Gateway; no registration or AWS apply. Pre-registration plan is 13 add, 1 change, 1 destroy and must be regenerated with the registration-created zone ID before apply | Public zone adds $0.50/month: idle $23.27 or one 24/7 task $47.74, before usage | Route 53 `.com` registration $16/year + hosted zone $6/year before tax; ACM and API subdomain $0 fixed | PR #50; Route 53 Domains, Route 53 DNS, and ACM prices checked 2026-08-23; Cost Explorer not queried |
| 2026-08-23 | Applied and live-observed | Registered `pharm-note.com`, reused hosted zone `Z04499632K1VT0S8NJYB3`, applied DNS/TLS and custom domains, then deployed backend revision `46` and the frontend custom API build; no mail records | Current one-task scenario remains **$47.74/month** before traffic, logs, storage growth, tax, or credits | $16/year registration/renewal plus $6/year hosted zone; ACM and `api` subdomain $0 fixed | Infrastructure run 32608910465; backend run 32609142704; frontend run 32609652902; post-apply plan no changes; Cost Explorer not queried |
| 2026-08-23 | Configured and locally tested; not applied | Add `dapharm.pharm-note.com` to the existing Amplify `main` association, frontend certificate SAN/validation, outputs, and both CORS layers while keeping the apex and internal `demo` workspace compatibility | No fixed-cost delta; active scenarios remain $23.27 idle or $47.74 with one 24/7 task before usage | No new registration or hosted zone; non-exportable ACM SAN and Amplify hostname add $0 fixed | `feat/dapharm-web-domain` and `test/dapharm-web-domain`; 4 prototype Terraform tests passed; DNS was absent before apply; Cost Explorer not queried |
| 2026-08-28 | Configured and locally tested; not applied | Add SES invitation identity, Easy DKIM, custom MAIL FROM MX/SPF, DMARC, exact-identity task-role send permission, and conditional ECS email settings | No fixed-cost delta; outbound usage is $0.16/1,000 on Essentials or $0.10/1,000 à la carte, plus $0.12/GB attachment data; invitations configure no attachments | None | QA-18 email platform stack; official SES pricing checked 2026-08-28; 4 prototype Terraform tests passed; no plan/apply, SES verification, delivery, or Cost Explorer query |
| `YYYY-MM-DD` | `Estimated / Observed / Invoiced` | `Example: RDS db.t4g.micro → db.t4g.small` | `old → new; delta` | `registration, renewal, issuance, migration, or none` | `commit/PR + pricing retrieval date + billing period if applicable` |

## Official pricing sources

- [AWS Price List Query API](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/using-price-list-query-api.html)
- [RDS for PostgreSQL pricing](https://aws.amazon.com/rds/postgresql/pricing/)
- [AWS Fargate pricing](https://aws.amazon.com/fargate/pricing/)
- [AWS Systems Manager pricing](https://aws.amazon.com/systems-manager/pricing/)
- [Amazon VPC pricing](https://aws.amazon.com/vpc/pricing/)
- [API Gateway pricing](https://aws.amazon.com/api-gateway/pricing/)
- [AWS Cloud Map pricing](https://aws.amazon.com/cloud-map/pricing/)
- [EFS pricing](https://aws.amazon.com/efs/pricing/) and [AWS Backup pricing](https://aws.amazon.com/backup/pricing/)
- [Amplify pricing](https://aws.amazon.com/amplify/pricing/)
- [ECR pricing](https://aws.amazon.com/ecr/pricing/)
- [CloudWatch pricing](https://aws.amazon.com/cloudwatch/pricing/)
- [Secrets Manager pricing](https://aws.amazon.com/secrets-manager/pricing/)
- [KMS pricing](https://aws.amazon.com/kms/pricing/)
- [S3 pricing](https://aws.amazon.com/s3/pricing/)
- [Route 53 pricing](https://aws.amazon.com/route53/pricing/)
- [Route 53 domain registration](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/domain-register.html)
- [Route 53 supported registration TLDs](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/registrar-tld-list.html)
- [ACM pricing](https://aws.amazon.com/certificate-manager/pricing/)
- [Amazon SES pricing](https://aws.amazon.com/ses/pricing/)
- [Gabia domain pricing and `.kr` policy](https://domain.gabia.com/regist/regist_domain.php)

## Optional UAT usage

2026-09-22 lifecycle implementation adds a separate five-version operator ECR repository to protect the backend repository's rollback retention. It has no repository subscription fee; stored images are metered. The official [ECR pricing page](https://aws.amazon.com/ecr/pricing/) was rechecked on this date: USD 0.10 per GB-month and no transfer charge for same-region Fargate pulls. For example, five distinct 100 MB images add about USD 0.05/month before shared-layer savings. This is an illustrative storage estimate, not measured compressed image storage. The one-off 0.5 vCPU/1 GiB operator and main migration each incur compute/IPv4 only while running; 10 minutes at the existing UAT hourly estimate is about USD 0.00557 per task. Verification manifests, KMS requests, capacity-metric API calls and one-time schedules add metered usage under existing resources. No new fixed-capacity service or key is purchased. Record actual image bytes and execution seconds after delivery.

| Change date | Added behavior | Cost effect |
| --- | --- | --- |
| 2026-09-22 | Bounded clone/migration jobs; five-version operator images; manifests and recovery/stop schedules | Usage-only compute, IPv4, storage and requests; unchanged RDS capacity and standing task count |

UAT creates no additional RDS, NAT gateway, load balancer, hosted zone, customer-managed KMS key, Secrets Manager secret, or dedicated VPC Link. The existing instance shares CPU/memory/storage headroom with the clone. Standard SSM and AWS-managed encryption avoid a new per-secret/key standing charge. A stopped UAT ECS service consumes no task/IPv4 hours. When enabled for testing, 0.5 vCPU + 1 GiB + one public IPv4 is approximately USD 0.03339/hour in Seoul using the 2026-09-22 planning price snapshot (about USD 1.34 for 40 hours); this excludes request, logging, storage, backup, transfer and build usage. UAT logs retain seven days. Clone data/signatures and retained rollback generations increase shared storage/backup usage. The lifecycle must verify a durable one-time stop before start; a subdomain alone does not guarantee an unchanged bill.


Observed at 2026-09-22 14:29 UTC: one private RDS still has 20 GiB allocated; active UAT uses 20,682,431 logical database bytes and the quarantined candidate 20,649,663 bytes. Five operator image manifests sum to 318,228,479 bytes; shared layers mean this is not billed unique storage. Existing EFS signatures, logs, build runs, transient operator/migration/application tasks and requests remain usage charges. Cost Explorer was not queried and no exact final bill is claimed. See [observed inventory](../../implementations/uat-platform/evidence/shared-resources.json).

The seven recent stopped operator tasks retained by ECS ran for a summed 850.078 seconds, spanning starts/stops from 22:41:58 to 23:29:25 KST. This is a bounded observed subset and execution time, not a complete billed-duration total; app and migration usage is separate.


## Optional SMTP preparation — 2026-09-29

The SMTP path references two operator-created **Standard SecureString** parameters with the existing AWS-managed `aws/ssm` key. [Systems Manager pricing](https://aws.amazon.com/systems-manager/pricing/) rechecked 2026-09-29 lists no additional charge for Standard parameters or standard-throughput interactions. This adds no per-secret subscription or customer-managed-key monthly fee. KMS request charges can apply to SecureString encryption/decryption, and existing compute, logging and network usage remain metered; see [SecureString encryption](https://docs.aws.amazon.com/systems-manager/latest/userguide/secure-string-parameter-kms-encryption.html). No higher-throughput or Advanced tier is requested.

The owner selected an existing Gmail account with at most 100 invitations/month; this preparation purchases no mailbox or provider subscription. Provider terms/limits remain external, and the volume is an operating estimate, not measured usage. SMTP sends do not incur SES outbound-message charges; retained SES identity/DNS and compatibility IAM add no new fixed resource. No SNS, Secrets Manager secret, customer-managed key, RDS, NAT, task capacity or standing service is added. The private address/password remain outside Git. No live configuration changed, so no new observed charge is claimed and Cost Explorer was not queried.

| Change date | Evidence state | Added behavior | Cost effect |
| --- | --- | --- | --- |
| 2026-09-29 | Configured and locally tested; not applied | Optional SMTP, two exact Standard SecureString references, selected TLS egress; retain SES grant through cutover | No new fixed AWS or purchased mailbox charge; existing/request/network usage remains metered; no actual invoice claimed. [Feature PR #93](https://github.com/ysbc1247/pharmacy_infrastructure/pull/93), official SSM pricing checked 2026-09-29 |


### SMTP infrastructure applied — 2026-09-29 15:13 KST

The user provisioned the two Standard SecureString values and approved the existing-account SMTP path. [Apply 36529869791](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/36529869791) registered the new main task template, exact parameter-read IAM policy and TCP 587 egress. It added no standing capacity, paid mailbox subscription, Secrets Manager resource or customer-managed key. Existing service revision 85 remained at one healthy task; backend SMTP rollout and production delivery were still pending at this timestamp. The Standard SSM/no-fixed-fee assumptions above remain unchanged; encryption requests, network, compute and logs remain metered. No billing export was queried and no exact charge is claimed.

| Change date | Evidence state | Added behavior | Cost effect |
| --- | --- | --- | --- |
| 2026-09-29 15:13 KST | Applied; template readiness verified, runtime adoption pending | Two operator-provisioned Standard SecureStrings, exact IAM read grant and SMTP egress; existing service unchanged | No additional fixed capacity/subscription; metered requests and existing usage remain. Infrastructure main `26c1af6b`, apply 36529869791. |


At 2026-09-29 15:40 KST, [backend deployment 36531485669](https://github.com/ysbc1247/pharmacy_backend/actions/runs/36531485669) had adopted SMTP as healthy revision 87 with desired/running count 1/1, and the bounded production invitation receipt/activation passed. Two real invitations were sent in total (one local and one production). No standing capacity or provider subscription was added, and no additional infrastructure apply retired SES permission. Existing metered usage remains; invoice amounts are unknown because billing was not queried.

## Shared main/UAT allocation — 2026-10-10

The owner chose two application processes inside the existing main Fargate task and accepted shared memory/restart risk. AWS Price List API rates rechecked on 2026-10-10 for Seoul Linux/x86 were **$0.04656/vCPU-hour** (`APN2-Fargate-vCPU-Hours:perCPU`) and **$0.00511/GB-hour** (`APN2-Fargate-GB-Hours`), effective 2026-07-01. The task retains 0.5 vCPU and 1 GiB: **$0.02839/hour**, unchanged from the existing allocation. AWS [Fargate pricing](https://aws.amazon.com/fargate/pricing/) bills requested task capacity over running time, not container count.

Main remains one running task/public IPv4; standalone UAT remains zero. The shared gateway is another small container within that allocation, not a new task, load balancer, NAT or fixed-charge service. Deployment maximum 100% avoids adding a second task during rollout, with accepted downtime. Existing RDS/storage/domain/keys/secret subscriptions are unchanged. Incremental standing compute and IPv4 capacity cost is **$0** relative to the one-task baseline; it also removes the earlier extra standalone-UAT task-hours. API requests, logs, storage, encryption and transfer remain usage-based, so this is not a guarantee of an identical total invoice.

| Change date | Evidence state | Added behavior | Cost effect |
| --- | --- | --- | --- |
| 2026-10-10 | Configuration/local validation; live evidence belongs in the shared-task runbook | Main/UAT/gateway inside one 512 CPU/1024 MiB task, standalone UAT zero, 0/100 deployment | No additional standing compute/IP or fixed-charge resources; variable usage remains. No invoice queried. |

## Shared-task memory increase — 2026-10-11

After an observed UAT container OOM restarted both APIs, the owner approved increasing shared-task memory from 1 GiB to 2 GiB, retaining 0.5 vCPU, one running task/public IPv4 and zero standalone UAT tasks. Main/UAT hard limits rise from 560/400 MiB to 960/896 MiB; JVM heap caps remain 224/128 MiB. Legacy main-only, standalone UAT, operator and migration task sizes remain unchanged.

AWS Price List API rates rechecked on 2026-10-11 for `ap-northeast-2`, Linux/x86 On-Demand, are $0.04656/vCPU-hour (`APN2-Fargate-vCPU-Hours:perCPU`) and $0.00511/GB-hour (`APN2-Fargate-GB-Hours`), effective 2026-07-01. [AWS Fargate pricing](https://aws.amazon.com/fargate/pricing/) charges requested task resources for runtime.

| Item | Formula | USD estimate |
| --- | --- | ---: |
| Previous shared compute, 730 hours | `(0.5 * 0.04656 + 1 * 0.00511) * 730` | 20.72 |
| Approved shared compute, 730 hours | `(0.5 * 0.04656 + 2 * 0.00511) * 730` | 24.46 |
| Incremental memory, 730 hours | `1 * 0.00511 * 730` | **3.73** |
| Incremental memory, 30 / 31 days | `0.00511 * 720 / 744` | 3.68 / 3.80 |

The delta uses unrounded values (24.455 - 20.7247 = 3.7303). Public IPv4 remains $3.65 per 730 hours; database, storage configuration, network, domains and task count do not change. This is a configured incremental estimate before tax, credits, discounts and variable traffic/log/storage charges; no invoice or account-wide billing export was queried. Deployment maximum remains 100%, so task replacement still interrupts both APIs.

| Change date | Evidence state | Capacity change | Cost consequence |
| --- | --- | --- | --- |
| 2026-10-11 | Owner authorized; validated configuration; live evidence in shared-task runbook | Shared task 512 CPU/1024 to 2048 MiB; main/UAT limits 960/896 MiB; one task/IP | +$0.00511/hour, +$3.73 per 730 hours before tax; no new fixed-charge resource |

### 2026-10-11 — UAT retirement

2026-10-11: Owner retired UAT; main-only capacity remains 0.5 vCPU/2 GiB. Same verified CPU/memory rates and $24.455 monthly compute estimate; no data/storage deletion or new task/IP. Apply/runtime results are recorded separately in the retirement runbook.
