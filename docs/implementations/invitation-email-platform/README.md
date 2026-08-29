# Invitation email platform

Status: configured and locally validated on 2026-08-28; not applied or externally delivery-tested.

## 2026-08-29 live audit

Read-only production checks confirm the apply boundary is still open:

- the minimal historical CORS preflight returns allow headers, but the real
  browser header set (`Idempotency-Key`, `If-Match`, and `X-Correlation-Id` in
  addition to authorization/content/tenant) returns HTTP 200 without any
  `Access-Control-Allow-*` headers and is therefore blocked by the browser;
- correlation IDs from the two checks were
  `0db5e79f-14a2-4940-84c1-6a8213f27793` (minimal allowed) and
  `65c501fa-538b-46aa-9e46-a406ce8efa00` (real set blocked);
- SES v2 reports that the `pharm-note.com` email identity does not exist;
- the deployed backend task definition contains no `INVITATION_*` environment
  values.

A refreshed read-only check after the corrective QA merges returned the same
blocked browser behavior with correlation ID
`4342ed4a-7609-4889-a3e8-f223e63a1f3b`, and SES still returned
`NotFoundException` for `pharm-note.com`. Protected Terraform Plan run
[`33233805855`](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/33233805855)
then succeeded from `main` against remote state with `10 to add, 1 to change,
1 to destroy`. The destroy is the expected immutable ECS task-definition
replacement. The reviewed diff is limited to:

- adding `Idempotency-Key`, `If-Match`, and `X-Correlation-Id` to API Gateway
  CORS and exposing `X-Correlation-Id`;
- creating the SES domain identity and custom MAIL FROM configuration;
- creating three DKIM records, DMARC, MAIL FROM MX, and MAIL FROM SPF;
- creating the exact-identity `ses:SendEmail` task-role policy; and
- registering the replacement task definition with the SES provider, From
  address, activation URL, and AWS Region values.

The plan contains no unrelated managed-resource change. It was not applied.

This repository's implementation is therefore merge-complete but not
apply-complete, resource-ready, deployed, or externally accepted. No
Terraform apply or production mutation was performed during this audit.

## Purpose and boundaries

The prototype backend now has a fail-closed AWS delivery path for Admin user invitations. Terraform owns the verified sender identity, authentication DNS, least-privilege send permission, and the exact runtime values consumed by the backend. The backend owns invitation tokens, message composition, delivery attempts, and API behavior. This change does not provide mailbox hosting, inbound email, a campaign system, or a general-purpose mail permission.

The infrastructure exists only when `domain_name` is non-empty. The explicit managed-endpoint fallback creates no SES identity, mail DNS records, or SES IAM policy and injects no invitation provider values into the ECS task.

## Configured contract

For the default `pharm-note.com` domain, [`email.tf`](../../../environments/prototype/email.tf) declares:

- one SES v2 domain identity for `pharm-note.com` using 2048-bit Easy DKIM;
- three SES-generated DKIM CNAME records in Route 53;
- the custom MAIL FROM domain `bounce.pharm-note.com` with `REJECT_MESSAGE` on MX failure;
- an MX record to `feedback-smtp.ap-northeast-2.amazonses.com` and an SPF TXT record for Amazon SES;
- `_dmarc.pharm-note.com` in monitoring mode: `v=DMARC1; p=none; adkim=r; aspf=r`;
- one inline ECS task-role policy allowing only `ses:SendEmail` on the exact domain identity ARN.

[`ecs.tf`](../../../environments/prototype/ecs.tf) conditionally injects `AWS_REGION`, `INVITATION_PROVIDER=ses`, `INVITATION_FROM_ADDRESS=invite@pharm-note.com`, and `INVITATION_ACTIVATION_URL_TEMPLATE=https://dapharm.pharm-note.com/activate`. It deliberately does not inject a same-account delegation identity ARN. If the company hostname is disabled while the root domain remains configured, the activation route falls back to `https://pharm-note.com/activate`.

[`outputs.tf`](../../../environments/prototype/outputs.tf) exports the SES identity ARN, sender address, and activation URL for review. Every output is `null` when the custom domain is disabled.

## Authentication and delivery sequence

1. Terraform creates the SES domain identity and publishes the Easy DKIM records.
2. Route 53 publishes MAIL FROM MX/SPF and monitoring-mode DMARC records.
3. SES verifies the domain from DNS and uses the custom MAIL FROM domain for envelope alignment.
4. The ECS backend task receives only the conditional provider, sender, region, and activation route.
5. The task role authorizes `ses:SendEmail` only for the verified PharmNote identity.
6. The backend sends with the verified `FromEmailAddress` and omits SES v2 `FromEmailAddressIdentityArn`, which is reserved for a separately approved cross-account sending-authorization policy.

The infrastructure does not weaken invitation creation if delivery fails: the backend returns an explicit delivery error while preserving the invitation state needed for controlled retry. Token security and activation validation remain backend responsibilities.

## CORS compatibility

QA-18 also requires conditional web updates to cross the API boundary. API Gateway and the backend therefore allow the same request headers: `Authorization`, `Content-Type`, `Idempotency-Key`, `If-Match`, `X-Correlation-Id`, and `X-Tenant-Subdomain`; clients can read `X-Correlation-Id`. This prevents API Gateway from rejecting the `If-Match` preflight before the application can enforce optimistic concurrency.

## 2026-08-29 delivery correction

The first deployed remediation injected the domain ARN and sent it as
`FromEmailAddressIdentityArn`. That member is a delegation contract for SES
sending authorization, not the normal selector for a same-account verified
identity. A mailbox-simulator send passed and masked the defect, while a resend
to a separately verified real recipient still returned `AccessDenied`. The
corrected infrastructure retains the exact-resource task-role policy and removes
only the delegation environment value. Runtime sign-off now requires both the
simulator and a verified real recipient while SES remains sandboxed.

## Validation and release boundary

The final local validation on 2026-08-28 completed successfully:

- `terraform fmt -check -recursive`;
- prototype `terraform init -backend=false` and `terraform validate`;
- prototype `terraform test`: four runs passed, including the default domain, company-hostname fallback, no-domain fail-closed path, SES DNS records, least-privilege IAM, ECS values, outputs, and CORS header contract.

The original 2026-08-28 validation was local only. Subsequent apply and runtime probes established the SES domain, DKIM, MAIL FROM, DMARC, exact task-role policy, sandbox status, and simulator acceptance, but the delegation-field remediation failed against a verified real recipient. Those dated observations do not validate this corrective revision. A fresh plan/apply, backend deployment, simulator send, real verified-recipient send, recipient inbox check, and activation exercise remain separate proofs and must not be inferred from local validation.

Before apply, review a fresh remote-state plan for only the expected SES identity, mail DNS records, IAM policy, API Gateway CORS update, and immutable ECS task-definition revision. After an explicitly authorized apply and backend deployment, verify SES identity/DKIM status, MAIL FROM status, public DNS, a real invitation to an approved mailbox, the activation route, delivery status, and bounce handling before declaring email delivery live.

## Cost boundary

The identity, Easy DKIM configuration, custom MAIL FROM configuration, IAM policy, and added DNS records have no separate fixed monthly fee. SES sending is usage-based. The dated formula and evidence are recorded in the bilingual [infrastructure cost ledger](../../operations/infrastructure-costs/README.md). No dedicated IP, Virtual Deliverability Manager, Mail Manager endpoint, or inbound processing is configured.
