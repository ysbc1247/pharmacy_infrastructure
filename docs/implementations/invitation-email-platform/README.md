# Invitation email platform

Status: SES infrastructure and the verified-recipient sandbox IAM correction were applied on 2026-08-29. That delivery established provider acceptance for the mailbox simulator and one verified Gmail recipient, user-confirmed inbox receipt, and account activation. It did not enable arbitrary recipients. The 2026-09-29 read-only [QA-55 investigation](../../operations/invitation-delivery/README.md) confirms that SES remains sandboxed and the deployed task role still permits only the existing verified mailbox and simulator; the reported recipient failed with `ses_accessdeniedexception`. General invitation delivery remains blocked pending separately approved provider remediation and delivery acceptance.

On 2026-09-29 the user explicitly authorized release of the validated application fixes while deferring QA-55 delivery and SES production access. The current invitation process and AWS permissions remain unchanged. This release waiver is not a delivery pass; the investigation and unsubmitted request draft remain a deferred operational follow-up.

## 2026-08-29 pre-apply live audit (historical)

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
- one inline ECS task-role policy allowing only `ses:SendEmail` on the exact domain identity ARN and, while the SES account is sandboxed, the exact configured verified-recipient identity ARNs; the same statement constrains `ses:FromAddress` and `ses:Recipients`.

[`ecs.tf`](../../../environments/prototype/ecs.tf) conditionally injects `AWS_REGION`, `INVITATION_PROVIDER=ses`, `INVITATION_FROM_ADDRESS=invite@pharm-note.com`, and `INVITATION_ACTIVATION_URL_TEMPLATE=https://dapharm.pharm-note.com/activate`. It deliberately does not inject a same-account delegation identity ARN. If the company hostname is disabled while the root domain remains configured, the activation route falls back to `https://pharm-note.com/activate`.

[`outputs.tf`](../../../environments/prototype/outputs.tf) exports the SES identity ARN, sender address, and activation URL for review. Every output is `null` when the custom domain is disabled.

## Authentication and delivery sequence

1. Terraform creates the SES domain identity and publishes the Easy DKIM records.
2. Route 53 publishes MAIL FROM MX/SPF and monitoring-mode DMARC records.
3. SES verifies the domain from DNS and uses the custom MAIL FROM domain for envelope alignment.
4. The ECS backend task receives only the conditional provider, sender, region, and activation route.
5. The task role authorizes `ses:SendEmail` only for the verified PharmNote sender identity and temporary exact verified-recipient identities required by the SES sandbox.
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
first correction retained the exact sender resource and removed only the
delegation environment value.

That correction was necessary but insufficient. A second deployed-task probe
showed the simulator succeeding while the same task role still failed for the
verified real recipient. A direct send with a broader operator identity
succeeded, and IAM policy simulation isolated the remaining implicit deny to
the recipient identity ARN: the sandbox evaluates that verified destination in
addition to the sender identity. The corrective policy therefore keeps the
exact sender resource, adds only explicitly configured verified-recipient
identity ARNs, and constrains both `ses:FromAddress` and `ses:Recipients`. It
does not use `Resource = "*"`.

The failed delivery claim exposed a validation flaw: provider simulator
acceptance was reported as if it proved real-recipient delivery. Future runtime
sign-off must use the deployed ECS task role for both the SES simulator and one
approved verified mailbox, then separately record provider acceptance, inbox
receipt, and activation. A direct operator send may diagnose SES health but
cannot satisfy the application delivery gate.

### Corrective runtime evidence

- Infrastructure PR [#66](https://github.com/ysbc1247/pharmacy_infrastructure/pull/66) merged the exact verified-recipient IAM resources as `3fa9f8183296ef6054c4b323b2c0563622b4fc4d`.
- Infrastructure PR [#67](https://github.com/ysbc1247/pharmacy_infrastructure/pull/67) merged protected-workflow wiring and durable validation rules as `9c08175832f18bc6188b3fa04d273245d824518f`.
- Protected [plan 33241493509](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/33241493509) ran from that exact `main` SHA and proposed only `0 to add, 1 to change, 0 to destroy`: an in-place update of `send-invitation-email`.
- Protected [apply 33241584298](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/33241584298) succeeded with the same scoped diff.
- The live inline policy contains only the `pharm-note.com` sender identity and the configured verified Gmail identity, plus exact `ses:FromAddress` and allowlisted `ses:Recipients` conditions. IAM policy simulation returned `allowed` for both resources.
- The deployed application resent to `success@simulator.amazonses.com` with HTTP 200, status `sent`, and correlation `eb30d87f-e75c-4dad-85a3-a23fc3a5ce45`.
- The deployed application resent to the verified Gmail identity with HTTP 200, status `sent`, timestamp `2026-08-29T07:48:15.793062Z`, and correlation `8105a254-92d2-4c16-8a0d-19d45a0daba9`.

The final two facts prove SES provider acceptance through the deployed ECS task role. The user subsequently confirmed Gmail inbox receipt and completed the activation flow. A read-only Admin API check then returned account status `active`, role `sales_rep`, version token `6`, invitation status `used`, `usedAt = 2026-08-29T08:38:03.163830Z`, and no delivery error. This proves link consumption and the server-side active transition; native tenant login remains a separate TestFlight UAT fact.

## Validation and release boundary

The final local validation on 2026-08-28 completed successfully:

- `terraform fmt -check -recursive`;
- prototype `terraform init -backend=false` and `terraform validate`;
- prototype `terraform test`: four runs passed, including the default domain, company-hostname fallback, no-domain fail-closed path, SES DNS records, least-privilege IAM, ECS values, outputs, and CORS header contract.

The original 2026-08-28 validation was local only. Subsequent apply and runtime probes established the SES domain, DKIM, MAIL FROM, DMARC, sender-only task-role policy, sandbox status, and simulator acceptance, but both the original delegation-field configuration and the first same-account correction failed against the verified real recipient for distinct authorization reasons. The corrective protected plan/apply, live policy simulation, simulator send, real verified-recipient provider acceptance, user-confirmed inbox receipt, invitation consumption, and account activation now pass. Native tenant login remains a separate TestFlight UAT proof and must not be inferred from activation.

For future sandbox-recipient changes, review a fresh remote-state plan for only the expected IAM policy change: exact verified-recipient resource ARNs and sender/recipient conditions. After the explicitly authorized apply, verify the live inline policy, simulate the deployed task role against every sender and recipient resource, send through the application to the simulator and approved mailbox, and separately confirm inbox receipt and activation before declaring email delivery live. No backend redeploy is required when only the attached task-role policy changes.

## Cost boundary

The identity, Easy DKIM configuration, custom MAIL FROM configuration, IAM policy, and added DNS records have no separate fixed monthly fee. SES sending is usage-based. The dated formula and evidence are recorded in the bilingual [infrastructure cost ledger](../../operations/infrastructure-costs/README.md). No dedicated IP, Virtual Deliverability Manager, Mail Manager endpoint, or inbound processing is configured.


## Optional SMTP transport preparation — 2026-09-29

The default SES configuration and historical evidence above remain unchanged. [`invitation_smtp.tf`](../../../environments/prototype/invitation_smtp.tf) adds an explicit `smtp` provider choice with authenticated `starttls`/587 or `implicit`/465, validated host/from fields and a matching main-only outbound port. Main ECS username/password values come from exact operator-created Standard SecureString references outside `/main/runtime/`; the main execution role alone receives `ssm:GetParameters` for those two ARNs. Terraform stores no SMTP credential values and creates no mailbox, Secrets Manager resource or customer-managed key. Empty-domain and UAT deployments remain unable to send.

`invitation_ses_send_enabled` defaults to true so existing SES tasks retain their exact grant while the new template is registered. The service ignores Terraform task-definition changes. The backend deployment must read the verified latest family revision and render the final reviewed immutable image before switching service tasks; the Terraform `:bootstrap` image must never be deployed directly. Only a separate reviewed change after SMTP rollout/acceptance may retire the old SES grant. SES identity/DNS are retained; rollback must restore permission before returning to SES.

The [SMTP operations guide](../../operations/invitation-smtp/README.md) records private credential setup, protected inputs, read-only plan boundaries, cutover, rotation and acceptance. Local validation passed 21 prototype plans, two bootstrap plans, format/validate/lint/workflow/tunnel checks and both default/UAT-enabled security scans. At the preparation checkpoint, no cloud mutation or email send had occurred. The coordinated read-only remote-state review identified protected UAT input omissions; the SMTP operations guide records the required preservation before apply. The user subsequently provisioned both Standard SecureStrings (version 1 metadata verified without reading values), and the corrected read-only proposal has only the expected main task-template, execution-policy and TCP587 changes. Protected-input correction/apply, deployed SMTP behavior, receipt and activation remain separate unverified gates; QA-55's prior release waiver is not a delivery pass.


## Applied SMTP infrastructure — 2026-09-29 15:13 KST

The user approved the SMTP configuration and bounded local/production acceptance sequence. The local invitation reached the owner and activation completed. Infrastructure PRs #95 → #94 → #93 merged in their original immediate-parent chain; the required operator security-build repair followed in #96. Final main `26c1af6b4956946bdfc301d8699931b5f9c9c07b` passed [CI 36529400190](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/36529400190), [trusted plan 36529596323](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/36529596323) and [protected apply 36529869791](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/36529869791).

The exact applied actions were the main task-template replacement, one exact SMTP execution-role parameter-read policy and TCP 587 egress. Protected settings preserve enabled UAT, active baseline-02, retained baseline-01 and runtime enforcement. SES permission, DNS, EFS, RDS and capacity are unchanged. Read-only post-apply verification found ACTIVE template revision 86 with the correct SMTP configuration and references; service revision 85 and its image remained healthy and unchanged. The bootstrap template must be adopted only through the backend's immutable-image rendering workflow.

Backend SMTP deployment and the production receipt/activation test remain pending at this timestamp; QA-55 is not complete. The [operations guide](../../operations/invitation-smtp/README.md#applied-infrastructure--2026-09-29-1513-kst) records exact evidence and remaining gates. No private address, password, activation token or raw plan is committed.


## Deployed SMTP acceptance — 2026-09-29 15:40 KST

Backend main `0882d378b4c49b8d177a78432977229bac793887` passed [CI 36530267102](https://github.com/ysbc1247/pharmacy_backend/actions/runs/36530267102) and [deployment 36531485669](https://github.com/ysbc1247/pharmacy_backend/actions/runs/36531485669). It adopted template 86 as healthy revision 87 with immutable image `sha256:702e599513403da5a70921691a1d480b6eb055b91259b9d3fe1a281e76be78df`, zero HIGH/CRITICAL ECR findings and both readiness endpoints `UP`. The bootstrap template was not deployed directly.

The second approved real invitation was sent through the deployed web application at `2026-09-29T06:39:33.208951Z`. The owner confirmed receipt and activation. Persisted API evidence is account `active`, invitation `used`, one attempt, no delivery error, exactly 172800 seconds from creation to expiry and `usedAt=2026-09-29T06:40:27.020572Z`. This closes QA-55's production delivery/activation gate; local receipt alone was not used as production proof. Two of two authorized sends are consumed. No private recipient, credentials, token, additional send or SES-grant retirement is included. Full sanitized scope and separate evidence boundaries are in the [operations acceptance record](../../operations/invitation-smtp/README.md#deployed-smtp-and-production-acceptance--2026-09-29).
