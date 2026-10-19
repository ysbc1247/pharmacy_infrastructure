# Optional SMTP invitation delivery

Status, **2026-09-29 15:40 KST**: infrastructure apply, backend SMTP rollout and production delivery/activation acceptance have passed. The backend adopted configuration template 86 as healthy service revision **87** with its reviewed immutable image. The owner confirmed production inbox receipt and activation; the exact API record is `active` / `used`, with one delivery attempt, no error and a 172800-second invitation lifetime. Both authorized real invitations are consumed (one local, one production); no additional send is implied. SES permission remains available for rollback, and UAT isolation is preserved.

The user selected their existing Gmail account and expects at most 100 invitations per month. The address is private operator input; it must never enter Git. The user created an app password and stored it privately; only parameter metadata was checked. There is no new mailbox subscription, DNS change, SNS setup or SES production-access request in this path. Gmail delivery limits and account restrictions still apply; the volume estimate is not a delivery guarantee.

## Configuration and ownership

Terraform supports `invitation_provider = "ses"` (default) or `"smtp"`. SMTP requires a nonempty domain so the existing HTTPS activation URL remains valid. The empty-domain fallback injects no invitation configuration and cannot select SMTP. UAT remains `unconfigured`, receives no SMTP credentials and has no SMTP egress.

| Protected environment variable | Terraform variable | Approved Gmail value |
| --- | --- | --- |
| `INVITATION_PROVIDER` | `invitation_provider` | `smtp` |
| `INVITATION_SES_SEND_ENABLED` | `invitation_ses_send_enabled` | `true` through rollout and acceptance |
| `INVITATION_FROM_ADDRESS` | `invitation_from_address` | Owner-approved Gmail address, supplied privately |
| `INVITATION_SMTP_HOST` | `invitation_smtp_host` | `smtp.gmail.com` |
| `INVITATION_SMTP_PORT` | `invitation_smtp_port` | `587` |
| `INVITATION_SMTP_TLS_MODE` | `invitation_smtp_tls_mode` | `starttls` |

When a cutover is authorized, the `prototype` and `prototype-apply` environments must contain the same effective values. Retain every existing domain, hosted-zone, sandbox-recipient, UAT generation and main-runtime-isolation input. An absent provider remains SES; absent port derives from mode. Only `starttls`/587 and `implicit`/465 are supported. Terraform rejects plaintext mode, mismatched ports, malformed host/sender, missing required SMTP fields and SES-permission retirement while SES remains selected. Never put username or password values in Terraform, GitHub variables, `.tfvars`, plans or workflow arguments.

The main application receives the existing `INVITATION_FROM_ADDRESS` and activation template plus `INVITATION_SMTP_HOST`, `INVITATION_SMTP_PORT` and `INVITATION_SMTP_TLS_MODE`. Its `INVITATION_SMTP_USERNAME` and `INVITATION_SMTP_PASSWORD` come only from ECS `secrets` references. Backend code owns authentication, mandatory TLS and certificate/hostname verification, finite timeouts, safe error codes and invitation lifecycle; infrastructure owns references, IAM and network access.

| ECS secret name | Operator-created Standard SecureString path |
| --- | --- |
| `INVITATION_SMTP_USERNAME` | `/pharmnote-prototype/main/invitation-smtp/SMTP_USERNAME` |
| `INVITATION_SMTP_PASSWORD` | `/pharmnote-prototype/main/invitation-smtp/SMTP_PASSWORD` |

Use account `876340401311`, region `ap-northeast-2`, and the default `alias/aws/ssm` key. Terraform neither creates nor reads these values. Only the main ECS execution role receives `ssm:GetParameters` on these two exact ARNs; no wildcard or write permission is added. These paths deliberately sit outside `/main/runtime/`, which the existing UAT maintenance operator can read. UAT task, execution and operator roles get no new access. A different customer-managed key would require a separately reviewed exact KMS permission; this change does not create one.

The main task security group gains outbound TCP only on the selected submission port. Its destination is `0.0.0.0/0` because security groups cannot match an external SMTP hostname; the configured host and backend TLS verification enforce the provider connection. Existing HTTPS, database, EFS and DNS paths remain. UAT gains no 465/587/25 rule.

## Owner setup

1. Follow Google's [2-Step Verification and app-password instructions](https://support.google.com/accounts/answer/185833?hl=en). Create an app password for PharmNote only after 2-Step Verification is enabled. Some account policies, Advanced Protection or security-key-only setups do not offer app passwords; stop and resolve that account limitation instead of weakening authentication.
2. In the AWS Parameter Store console for the exact account/region above, create both named parameters as **Standard / SecureString**, encrypted with `alias/aws/ssm`. Username is the approved full Gmail address; password is the generated app password, never the normal Google password. A reviewed private user-run helper with hidden input is an alternative. Do not paste either value into chat, shell arguments/history, Git, screenshots or CI logs.
3. Inspect parameter metadata only to verify names, type and version. Do not print decrypted values. Keep the sender in private operator input and later protected environment variables; sender address is runtime configuration, not a password, and may appear in a private Terraform plan.
4. Follow the coordinated plan and cutover below only after approval. Creating parameters does not change the running service or send email.

Google's [SMTP configuration guidance](https://support.google.com/a/answer/176600?hl=en) documents `smtp.gmail.com`, STARTTLS 587 or SSL/TLS 465, full account username and an app password. This application uses authenticated SMTP submission, not Workspace IP relay. The sender must match the approved authenticated account unless a separately verified provider alias is deliberately configured.

## Read-only plan before permission to apply

The normal protected plan workflow runs only on trusted `main` and reads current environment values. It has no proposed-value inputs. Do not change protected variables just to preview a proposal and do not dispatch a task-branch workflow to bypass the trusted-main guard.

The release owner may prepare one coordinated local **review-only** plan from the exact reviewed tree. Pause conflicting Terraform/apply/UAT jobs first. Read current repository variables and each protected environment's variables with the GitHub API, applying environment overrides to repository values. Confirm both environments' effective deployment inputs agree; retain the current `DOMAIN_NAME`, `ROUTE53_ZONE_ID`, `INVITATION_SANDBOX_RECIPIENT_ADDRESSES`, `UAT_ENABLED`, `UAT_CLONE_ID`, `UAT_RETAINED_CLONE_IDS`, `MAIN_RUNTIME_ENFORCED` and `OIDC_PROVIDER_ARN`. Use the existing `AWS_REGION` and `TF_STATE_BUCKET`. The SMTP proposal changes only the six rows above. Do not substitute example zone IDs or reset clone/runtime values to defaults.

A read-only protected-variable comparison on 2026-09-29 found an **apply blocker**: `prototype` has `UAT_ENABLED=true`, `UAT_CLONE_ID=uat-20260922-baseline-02` and `MAIN_RUNTIME_ENFORCED=true`, but `prototype-apply` omits `UAT_ENABLED` and would default to false. Preserve true in the proposed plan. Before any authorized apply, explicitly align `prototype-apply` to `UAT_ENABLED=true` while preserving the clone and runtime flags; re-read both environments to verify. Never apply the destructive disabled-UAT default. A subsequent review-only remote-state plan found a second omission: both environments lack `UAT_RETAINED_CLONE_IDS`, while state retains access points for `uat-20260922-baseline-01` and the active `uat-20260922-baseline-02`. Preserve `UAT_RETAINED_CLONE_IDS=["uat-20260922-baseline-01"]` in the proposed plan and both protected environments before any authorized apply. Otherwise Terraform proposes deleting the retained rollback access point. The corrected read-only plan preserved that resource and left state unchanged. No protected variable was changed during preparation.

Use an isolated private directory, mode 0700, `umask 077`, and a fresh `TF_DATA_DIR`; do not reuse a checkout's cached backend metadata. Write proposed **non-password** Terraform inputs to a private JSON var file. Set `aws_region` from the verified environment. Verify the AWS account through `sts get-caller-identity` with the approved temporary-session profile. No SMTP `GetParameter` or secret-value read is needed for this plan because Terraform only constructs ARNs.

With `SMTP_REVIEW_DIR` and `SMTP_STATE_BUCKET` set from that private preparation, the review commands are:

```bash
rtk proxy env AWS_PROFILE=theokim-personal AWS_REGION=ap-northeast-2 \
  TF_DATA_DIR="$SMTP_REVIEW_DIR/terraform-data" \
  terraform -chdir=environments/prototype init -reconfigure -input=false \
  -lockfile=readonly -backend-config="bucket=$SMTP_STATE_BUCKET" \
  -backend-config="region=ap-northeast-2"

rtk proxy env AWS_PROFILE=theokim-personal AWS_REGION=ap-northeast-2 \
  TF_DATA_DIR="$SMTP_REVIEW_DIR/terraform-data" \
  terraform -chdir=environments/prototype plan -input=false -lock=false \
  -var-file="$SMTP_REVIEW_DIR/proposed.tfvars.json" \
  -out="$SMTP_REVIEW_DIR/review-only.tfplan"
```

The deliberate `-lock=false` avoids writing the S3 lock object for this coordinated read-only review. This plan is not an apply artifact: record the state object version before and after, reject concurrent change, never use it for apply, and regenerate with normal locking in the approved protected apply workflow. Plan refresh reads existing managed resources and state; legacy state/plan contents can contain existing platform secrets. Keep all raw state/plan/log files private, never attach them to GitHub, and publish only a redacted resource/action inventory. Do not run `state pull`, `show -json` to a public log, `apply`, `refresh`, `import` or secret inspection as an implied next step.

Expected **proposal**, to be confirmed against current state:

- Add one main execution-role inline policy for exactly two SSM parameter ARNs.
- Add one main security-group outbound rule on 587 for Gmail.
- Register a new main task-definition revision with provider/from/TLS fields and two secret references; inspect all other container fields for unintended drift.
- Retain the old exact SES send grant, SES identity and all mail DNS. No UAT, database, capacity, runtime count, public endpoint, other secret, provider-resource or namespace change is expected.
- The managed task definition's existing `:bootstrap` image is a template. **Do not run that revision directly.** The service's `task_definition` is ignored by Terraform, so apply alone must leave the currently running image and service revision intact.

Treat unexpected destroy/replacement or unrelated drift as a blocker. The task-definition replacement itself is expected; another replacement is not. Record exact action counts only from the fresh remote-state plan. Local mocked plans do not establish those counts.

## Verified proposal — 2026-09-29 14:40 KST

The release owner ran the isolated review-only plan from `e15d68e7a5bb658d81817373dd7dba8921061395` with the current protected inputs plus the SMTP proposal and both UAT preservation corrections. The S3 state object version was unchanged. The plan contains exactly three resource actions: replace the managed main task-definition revision, create the exact two-ARN `invitation_smtp_parameters` policy, and update the main security group by adding TCP 587 with no removed egress. The task definition changes only the five SMTP/provider/from environment entries and two secret references, plus provider empty/default normalization. EFS mounts and current image template are unchanged. No UAT, SES grant, DNS, capacity or other resource changes remain.

The raw plan and normalized delta inventory are private operator artifacts (`remote-plan-20260929T054038Z`). This is verified proposal evidence, not an applied plan or a runtime result. Regenerate under normal locking after the protected-input corrections are authorized and applied; never apply the unlocked review artifact.

## Applied infrastructure — 2026-09-29 15:13 KST

The user approved the reviewed configuration, rollout and two bounded invitation tests: one local test and one deployed-application test. The local send and owner-confirmed receipt/activation passed before infrastructure integration. No production test had been sent at this evidence timestamp.

The original stack merged in immediate-parent order [#95](https://github.com/ysbc1247/pharmacy_infrastructure/pull/95) → [#94](https://github.com/ysbc1247/pharmacy_infrastructure/pull/94) → [#93](https://github.com/ysbc1247/pharmacy_infrastructure/pull/93), retaining branches. Initial main CI correctly blocked on a cached operator-image `libexpat` vulnerability; [#96](https://github.com/ysbc1247/pharmacy_infrastructure/pull/96) requires the patched minimum and refreshes its runtime package stage without weakening security gates. Final infrastructure main is `26c1af6b4956946bdfc301d8699931b5f9c9c07b`.

| Evidence | Verified result |
| --- | --- |
| [Final-main CI 36529400190](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/36529400190) | Success, including refreshed operator-image security scan and real synthetic PostgreSQL clone/rollback rehearsal. |
| [Trusted-main plan 36529596323](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/36529596323) | Exactly the approved three resource actions; state object version unchanged by planning. |
| [Protected apply 36529869791](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/36529869791) | Success: replace the managed task template, create the exact two-ARN execution-role read policy, and add main TCP 587 egress. No other resource action. |
| Post-apply read-only verification, 15:13:36 KST | Latest ACTIVE family revision 86 has the approved host/TLS/sender and two SSM references. No credential values were read. |
| Running service at that timestamp | Revision 85, completed rollout, desired/running 1/1, existing backend image `sha256:bca22fc77642982faf540ced658ccdd5eeeabcfe4e16c1992fbc94e5eb467e01` unchanged. |
| Preserved boundaries | Exact prior SES policy fingerprint unchanged; no removed egress; UAT, EFS, RDS, DNS and capacity unchanged. |

Both protected environments contain the same approved SMTP values, `INVITATION_SES_SEND_ENABLED=true`, `UAT_ENABLED=true`, active clone `uat-20260922-baseline-02`, retained clone list `["uat-20260922-baseline-01"]` and main runtime enforcement. The previously discovered preservation omissions were corrected before the trusted plan/apply. Every unrelated variable was retained. SMTP secret entries remain operator-managed Standard SecureStrings using `alias/aws/ssm`; private addresses/passwords and raw plans are outside Git.

Revision 86 is a **configuration template**, with Terraform's `:bootstrap` image. The backend workflow must render its reviewed immutable image into that configuration before updating the service. Infrastructure readiness does not establish SMTP application deployment, inbox receipt or activation. The retained SES grant was not retired.

## Deployed SMTP and production acceptance — 2026-09-29

Backend main `0882d378b4c49b8d177a78432977229bac793887` passed [CI 36530267102](https://github.com/ysbc1247/pharmacy_backend/actions/runs/36530267102) and [deployment 36531485669](https://github.com/ysbc1247/pharmacy_backend/actions/runs/36531485669). The deployment adopted template 86, preserved its SMTP environment/secret references and rendered image `sha256:702e599513403da5a70921691a1d480b6eb055b91259b9d3fe1a281e76be78df`. ECR reported zero HIGH and CRITICAL findings. Revision 87 is the exclusive healthy rollout, desired/running 1/1; the bootstrap image was never deployed. Both the custom-domain and shipping execute-api readiness endpoints returned HTTP 200 / `UP`.

The second approved invitation was submitted through the deployed web application for the designated synthetic test account. Provider acceptance, owner confirmation and persisted activation were recorded separately:

| Acceptance boundary | Verified evidence |
| --- | --- |
| Deployed application send | Invitation `sentAt=2026-09-29T06:39:33.208951Z`, status `sent`, delivery attempt count 1 and no delivery error. |
| Recipient receipt | The owner explicitly confirmed receipt in the approved inbox. Address and message content remain private. |
| Activation | The owner confirmed completion; subsequent API reads returned account `active`, invitation `used`, `usedAt=2026-09-29T06:40:27.020572Z` and no delivery error. |
| Lifetime | Persisted creation/expiry values differ by exactly 172800 seconds (48 hours). |
| Authorization bound | Two real invitations sent out of two authorized: local acceptance plus deployed acceptance. No further send or retry occurred. |
| Evidence privacy | Credential values, email addresses and activation tokens were not recorded in the committed evidence. |

Private `backend-smtp-deployed-verification.json`, `production-invitation-sent.json`, `production-invitation-activated.json`, UI screenshots and `authorization.json` retain the detailed audit. The sent and activated captures each passed all seven explicit state/timestamp checks. This closes the QA-55 production delivery/activation gate; the earlier release waiver is no longer the evidence used for SMTP acceptance. Native/TestFlight delivery is a separate workflow and is not inferred from this result.

The SES grant remains enabled; no retirement apply was performed. Gmail delivery limits, ongoing mailbox monitoring and credential rotation remain operational responsibilities. This successful bounded acceptance is not a claim of an exact future invoice or unrestricted provider capacity.

## Approved cutover order

1. Finish review/merge/CI of infrastructure and the SMTP-capable backend. Record the currently running service revision and immutable image digest for rollback. Freeze competing backend deployments across configuration registration and adoption.
2. Verify both credential metadata entries exist. Set the approved SMTP values in both protected environments, keeping `INVITATION_SES_SEND_ENABLED=true`. Review a fresh trusted-main plan, then separately authorize the protected typed-confirmation apply. No SMTP credential value enters Terraform.
3. Apply first grants the exact execution-role access, then registers the task definition (an explicit dependency orders these). IAM propagation can lag; verify the grant before launching a task. Existing SES tasks retain their original exact sender grant during this interval. **The ECS service ignores `task_definition`; this apply does not cut it over.**
4. Verify the newly registered revision is the latest ACTIVE revision of the expected task family and contains the reviewed SMTP environment, role and secret references. Do not update the service to the Terraform template or run its `:bootstrap` image.
5. Run the separately approved backend deployment for the final reviewed SMTP-capable commit. Its existing `deploy-ecs.yml` reads the latest task family, renders that commit's immutable image digest into the template, performs the governed migration check, registers a new revision and updates the service. Verify no intervening deployment replaced the template. If one did, stop and restore the intended reviewed configuration through the normal process.
6. Confirm ECS rollout completion, expected task count/health, exact image digest and new revision. Inspect only config names/values and secret reference ARNs; never expose credentials. Test approved application delivery as below. Preserve old revision/image for rollback.
7. **Optional, separate change after acceptance:** set `INVITATION_SES_SEND_ENABLED=false` in both environments, review a second plan, and authorize removal of only `send-invitation-email`. Keep SES identity/DNS for rollback. SMTP runtime must already be healthy; never retire SES permission before the service has adopted SMTP.

## Delivery acceptance, rotation and rollback

Use the deployed application and an explicitly approved recipient/send. Record provider acceptance separately from inbox receipt, spam placement and one-time activation. Verify invitation status and application correlation ID (`providerMessageId` may be null for SMTP and does not prove receipt), safe error handling, same-user resend and activation state without logging tokens. No SES simulator send is required to prove the SMTP path. A passing SMTP stub test, healthy ECS service or provider `250` reply is not recipient receipt. QA-55 remains open until its delivery and activation rows pass or are explicitly waived.

The mailbox owner monitors delivery failures and bounces in the selected sender account; establish that the mailbox is monitored. This change creates no separate complaint webhook, SNS subscription or automated suppression processor. Do not infer those mechanisms from successful delivery.

ECS reads secret values only when starting a task. After password rotation, start a reviewed new task deployment and verify health/delivery; changing Parameter Store alone does not update running containers. Google password changes can revoke app passwords. Follow [ECS SSM secret injection](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/secrets-envvar-ssm-paramstore.html).

For rollback, retain SMTP parameter values until the SMTP tasks have stopped. If the SES grant was retired, restore it through reviewed Terraform **before** selecting and deploying the former SES configuration/image. Restore the complete prior provider/template and immutable image through the approved deployment path; reverting a variable or re-registering a template does not change the running service. Verify the old SES sandbox/recipient limitations still match the intended recipient. Never silently fall back to SES, broaden recipient permission, resend messages or mutate users during rollback.

## Validation and remaining gates

Local checks on 2026-09-29: 21 prototype and two bootstrap mock plans; backend-disabled initialization/validation; recursive format, TFLint, actionlint, tunnel script syntax/ShellCheck/help/regressions; normal and UAT-enabled HIGH/CRITICAL Trivy scans. All passed. Prototype initialization was repeated with an isolated `TF_DATA_DIR` after cached backend metadata caused a denied read-only S3 access; no cloud state changed. UAT lifecycle code was unchanged, so no clone rehearsal or live tunnel was started.

The former missing gates are now verified in the deployed acceptance record above. The protected apply and backend deployment remain distinct events, and owner-confirmed receipt plus persisted activation establish the outcome that local tests alone could not prove. See the bilingual [cost ledger](../infrastructure-costs/README.md) and [topology](../../architecture/infrastructure-topology/README.md).

## QA-69 sender spelling (2026-10-19)

The approved replacement sender is `PharmNoteHelp@gmail.com`. The sender variable now preserves approved casing while retaining whitespace and header-injection rejection. The existing STARTTLS main-task mock plan verifies this exact spelling reaches `INVITATION_FROM_ADDRESS`; SES defaults, IAM, secret references and retired UAT are unchanged.

This is configuration support, not a mailbox cutover. The current protected sender and privately inspected SMTP username still identify the previous mailbox. A cutover requires the new mailbox's operator-provisioned credentials (or a deliberately verified provider alias), aligned `INVITATION_FROM_ADDRESS` values in `prototype` and `prototype-apply`, a reviewed protected plan/apply and backend adoption of the new task template. No secret or live configuration was changed by this source update.

The owner explicitly waived real email testing: “you don't have to check it. just make it the gmail address and your job is done”. No invitation/resend was sent, and receipt/activation are waived rather than observed passes.

Local QA-69 validation: Terraform recursive formatting and both module validations passed; prototype mock plans 25/25 and bootstrap plans 2/2 passed. TFLint, actionlint, tunnel syntax/ShellCheck/help and tunnel regressions passed. Default and enabled-UAT configuration security scans are recorded separately; no live apply or UAT runtime operation was performed.
