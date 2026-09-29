# Invitation delivery diagnosis and QA-55 remediation

## Original SES diagnosis — 2026-09-29

Read-only evidence collected on **2026-09-29 05:47 KST (2026-09-28 20:47 UTC)**
ties [QA-55](https://www.notion.so/3e957ca303fc8028b96ed0b12acebafb) to the
existing SES sandbox recipient restriction. The screenshot's recipient is not
one of the task role's permitted recipients and is not a verified SES identity.
The application correctly retains the account in `pending_activation` and
records a failed invitation. Repeated application sends cannot resolve this
provider restriction.

This document prepares an operator action. No production-access request,
recipient verification message, invitation email, IAM update, Terraform apply,
or production account mutation was performed for this investigation. Delivery
and inbox receipt remain unverified for the reported recipient.

On **2026-09-29**, the user explicitly chose **“Release validated fixes; defer
QA-55 delivery”**, retained the current invitation process and deferred SES
production access. The validated application fixes and this diagnostic
documentation may proceed through release. This is a waiver of the delivery
gate for that release, not a delivery pass or QA-55 completion. All operational
steps below remain deferred and require separate authorization.

## Subsequent SMTP preparation — 2026-09-29

After the release waiver, the user selected their existing Gmail account for authenticated SMTP and created an app password. The private address and password remain outside this repository. The [SMTP operations guide](../invitation-smtp/README.md) defines exact operator-created Standard SecureString references, protected configuration, ordered cutover and separate delivery acceptance. Subsequent user provisioning is confirmed by version 1 Standard SecureString metadata only; the corrected remote-state proposal is verified, while runtime change and delivery remain unperformed. The SES evidence below remains a dated diagnosis of the former path; production access and SNS proposals remain deferred. QA-55 is not complete.

## Approved SMTP infrastructure delivery — 2026-09-29 15:13 KST

The user subsequently approved the existing-account SMTP rollout and two bounded invitation tests. The local application test was delivered and activated, with owner confirmation. Infrastructure main `26c1af6b4956946bdfc301d8699931b5f9c9c07b` passed CI, trusted plan and protected apply. Read-only verification confirms SMTP template revision 86, exact secret-reference access and TCP 587 egress while the existing API remains on healthy revision 85 and its previous image. SES permission remains intact; UAT and other resources are preserved.

The deployed SMTP backend and the second, production-path receipt/activation test are still pending at this timestamp. QA-55 remains incomplete; local receipt is not production proof. Follow the [applied evidence and cutover guide](../invitation-smtp/README.md#applied-infrastructure--2026-09-29-1513-kst). The historical SES production-access/SNS proposals below were not executed.

## Production acceptance passed — 2026-09-29 15:40 KST

The approved SMTP rollout is complete: backend main `0882d378b4c49b8d177a78432977229bac793887` passed CI and [deployment 36531485669](https://github.com/ysbc1247/pharmacy_backend/actions/runs/36531485669), adopting template 86 as exclusive healthy revision 87 with the reviewed image. Both readiness endpoints are `UP` and ECR has zero HIGH/CRITICAL findings.

The deployed web application sent the second authorized invitation at `2026-09-29T06:39:33.208951Z`. The owner confirmed inbox receipt and activation. Exact API reads then showed `active` / `used`, one delivery attempt, no error, the 172800-second lifetime and `usedAt=2026-09-29T06:40:27.020572Z`. Both authorized sends are consumed; no further retry is implied. Detailed private artifacts preserve the synthetic-account audit without committing the recipient, credentials or token. See the [production acceptance record](../invitation-smtp/README.md#deployed-smtp-and-production-acceptance--2026-09-29).

The QA-55 delivery/activation gate now passes on actual deployed SMTP evidence. The original SES diagnosis and release waiver below remain history; no SES production-access/SNS request was performed, and the exact SES grant remains for rollback.

## Observed evidence

| Boundary | Read-only result |
| --- | --- |
| AWS identity | Profile `theokim-personal`, account `876340401311`, region `ap-northeast-2`; selected per command without changing defaults. |
| SES account | `ProductionAccessEnabled=false`, `SendingEnabled=true`, enforcement `HEALTHY`; quota 200/day and 1/second. |
| Sender | `pharm-note.com` verified; DKIM and `bounce.pharm-note.com` MAIL FROM both `SUCCESS`. |
| Recipient identities | Exactly one verified personal mailbox, which differs from the QA-55 recipient. Personal addresses remain outside this repository. |
| Main runtime | `pharmnote-prototype/backend`, task definition `pharmnote-prototype-backend:84`, one desired and running task. |
| Runtime configuration | Provider `ses`, sender `invite@pharm-note.com`, activation URL `https://dapharm.pharm-note.com/activate`; no delegation identity ARN. |
| Task IAM | `send-invitation-email` restricts resources to the exact sender domain and verified recipient identity; `ses:FromAddress` is exact and `ses:Recipients` allows the existing verified mailbox plus `*@simulator.amazonses.com`. |
| Persisted failure | Latest matching invitation: `failed`, error `ses_accessdeniedexception`, one attempt, no `sent_at`; failure at `2026-09-28T14:19:53.297981Z`. Account remains pending. Nine earlier resends in the bounded query also failed with access denied and were later revoked. |
| SES review metadata | Mail type, website and review details are null in `GetAccount`. This does not prove that no console-only support case exists. |
| Support case discovery | `DescribeCases` returned `SubscriptionRequiredException`; case status is unavailable through this API. |
| Bounce/complaint settings | Account suppression reasons include `BOUNCE` and `COMPLAINT`; identity feedback forwarding is enabled; no identity configuration set is attached. Monitoring ownership and a working feedback inbox have not been verified. |

A follow-up read-only audit found no identity SNS notification topics, no SES
configuration sets and no SNS topics in Seoul. The application supplies only
`FromEmailAddress` and does not set `FeedbackForwardingEmailAddress`; the
existing feedback path therefore falls back to `invite@pharm-note.com`.
The custom MAIL FROM domain is not a monitored mailbox or a Gmail forwarder.
The user designated one private address for AWS contact and feedback ownership
and estimated at most 100 invitations per month. No working route to that
inbox, recipient-consent procedure or actual feedback handling has been
established. Keep the address outside Git.

If this work resumes, a same-region SNS Standard topic attached to both bounce
and complaint notifications is one option that does not require application
sender changes. It needs an exact-identity SES publish policy and an email
subscription confirmed by the mailbox owner. This is a proposal only: no topic,
subscription, verification message or configuration change was created. See
[SES feedback destinations](https://docs.aws.amazon.com/ses/latest/dg/monitor-sending-activity-using-notifications-email.html)
and [SES SNS notifications](https://docs.aws.amazon.com/ses/latest/dg/configure-sns-notifications.html).

The database query ran with `default_transaction_read_only=on`, an explicit
`BEGIN READ ONLY`, a ten-second statement timeout, and `ROLLBACK`. It selected
only invitation state/error/timestamps for the reported recipient through the
registered `127.0.0.1:35432` tunnel. No token, password hash, or email content was
queried. The tunnel was closed and its listener absence verified afterward.

The web status description has a separate defect: account status alone was
used to claim an invitation had been sent. Frontend repair must derive copy
from the invitation status and distinguish delivery-configuration failures
from retryable failures. No backend SES request change is justified by this
evidence.

## Read-only operator preflight

Run from this repository with the existing approved AWS profile. First verify
the expected account. Do not continue against another account or region.

```bash
rtk proxy aws sts get-caller-identity --profile theokim-personal
rtk proxy aws sesv2 get-account --profile theokim-personal --region ap-northeast-2
rtk proxy aws sesv2 get-email-identity --email-identity pharm-note.com --profile theokim-personal --region ap-northeast-2
rtk proxy aws sesv2 list-email-identities --profile theokim-personal --region ap-northeast-2
rtk proxy aws iam get-role-policy --role-name pharmnote-prototype-ecs-task --policy-name send-invitation-email --profile theokim-personal
rtk proxy aws ecs describe-services --cluster pharmnote-prototype --services backend --profile theokim-personal --region ap-northeast-2 --query 'services[].{TaskDefinition:taskDefinition,Desired:desiredCount,Running:runningCount}'
```

Use the returned task-definition ARN for the next read; do not assume revision
84 remains current. Select only invitation environment values, task role and
image identity. Keep private recipient addresses, credentials, tokens and
full provider responses in private operator artifacts rather than Git.

For an exact persisted failure, follow the [private RDS access
runbook](../rds-access/README.md), verify registered port ownership before
opening the tunnel, and keep both connection and transaction read-only. Never
reproduce a production failure by sending another invitation without explicit
authorization.

## Remediation choices

### General invitation delivery

1. Confirm the operating contact, recipient-request/consent procedure, expected
   transactional volume and who monitors bounce/complaint feedback. Existing
   SES suppression settings do not establish that an operational process or
   monitored mailbox exists.
2. Review the [production-access request draft](production-access-draft.md).
   Obtain explicit authorization before submitting an AWS request. Review
   any existing case in the SES console because Support API discovery is not
   available to the current account subscription.
3. After AWS approves, read `GetAccount` again and require
   `ProductionAccessEnabled=true` in `ap-northeast-2`.
4. Set `INVITATION_SANDBOX_RECIPIENT_ADDRESSES` to `[]` in both protected
   `prototype` and `prototype-apply` GitHub environments through the approved
   operator workflow. Prepare a fresh trusted-main remote-state plan. Existing
   Terraform already supports this transition; no new provider or IAM wildcard
   is needed.
5. Review a plan that removes only temporary recipient identity resources and
   the recipient condition from `send-invitation-email`, retaining
   `ses:SendEmail`, the exact `pharm-note.com` identity ARN and exact sender
   address. Resolve unexpected changes before a separately authorized apply.
6. Verify the live policy and deployed-role access, then perform the explicitly
   approved application delivery/activation acceptance below.

AWS production approval and IAM restriction removal are separate steps. Either
restriction left in place will still block general invitation delivery. See
[AWS sandbox and production-access requirements](https://docs.aws.amazon.com/ses/latest/dg/request-production-access.html).

### One recipient while retaining the sandbox

With explicit permission to send the verification message, create the exact
recipient email identity and have its owner complete verification. After SES
reports it verified in Seoul, add only that address to the same JSON list in
both protected environments, review the expected exact-recipient IAM change,
and obtain apply authorization. This supports that recipient only; it does not
enable arbitrary new users. Do not add an unverified address or broaden the
policy to work around the sandbox.

## Delivery acceptance and rollback

After the selected provider action and apply are separately authorized:

- Verify sender identity, DKIM, MAIL FROM, account access, current runtime
  configuration and the exact deployed task role.
- With explicit recipient/send authorization, send through the application to
  the SES mailbox simulator and the approved real mailbox. Record the request
  method/path, media type, correlation ID, resulting invitation state,
  `sent_at` and provider message ID; never record the activation token.
- Confirm inbox receipt with the recipient, then confirm one-time activation
  and persisted `used` / `active` transitions. Provider acceptance alone is
  insufficient. Keep native/TestFlight login evidence separate.
- Verify the failed/not-sent/sending/sent/expired/cancelled web states and
  retry semantics on synthetic local data, including preservation of the same
  user after a delivery failure.
- Do not mark QA-55 complete until these required delivery outcomes exist.
  The user's 2026-09-29 release waiver preserves this deferred acceptance row.

If unexpected recipients become permitted, restore the prior exact sandbox
recipient policy through a reviewed plan and authorized apply. Preserve every
invitation/audit row. Do not mutate users, resend mail, disable SES, or revoke
previously accepted messages as an implicit rollback.

## Validation of this preparation

The read-only commands and restricted database inspection above succeeded,
except Support case discovery as recorded. Documentation link and whitespace
checks are recorded with the PR. No Terraform configuration, provider,
resource, trust boundary, billable resource or deployment behavior changes in
this documentation-only preparation.
