# SES production-access request draft

**Deferred by the user on 2026-09-29; prepared, not submitted.** The user chose
to release the validated application fixes and keep the current invitation
process. This draft does not authorize an AWS request or permission change.
Region: `ap-northeast-2`. Account: `876340401311`.
Mail type: `TRANSACTIONAL`. Website: `https://pharm-note.com`.
Requested contact language: English. The user selected a private address for
AWS contact and feedback ownership; retain it only in private operator input.

## Draft use-case description

PharmNote is a business application for pharmacy sales, inventory and account
management. We request Amazon SES production access in ap-northeast-2 for
individual account-activation invitations. A tenant administrator registers a
user's email address and can send or resend an invitation. The requested scope
is transactional account activation, excluding marketing or bulk campaigns.

The application sends from invite@pharm-note.com. The pharm-note.com domain,
Easy DKIM and bounce.pharm-note.com custom MAIL FROM are verified. Invitations
contain HTML and plain-text alternatives and direct users to the Dapharm
activation page. Links expire after 48 hours and can be consumed once. Resend
revokes older usable links. The application records delivery failures and
keeps the account pending until activation; it does not create an active
account when email delivery fails.

The SES account currently has bounce and complaint suppression reasons
enabled and identity feedback forwarding enabled. The application has
per-user invitation rate limits. The operator must complete the recipient
request/consent, feedback monitoring and volume details below before this
draft can be submitted as a production-access request.

## Confirmed inputs and remaining facts

The user estimates **at most 100 invitations per month** and selected the same
private address for AWS contact and bounce/complaint ownership. These inputs
do not establish recipient consent or a working feedback route.

Before any future submission, confirm:

- How each invited person explicitly requests or agrees to receive the
  invitation, including invitations entered by an administrator.
- The monitored bounce/complaint destination, responsible operator and actual
  response/suppression process. Enabled forwarding alone is not evidence of
  a working inbox or monitoring.
- Expected daily distribution and peak send rate within the monthly estimate.
- Any existing case visible in the console.

Do not replace these missing facts with assumed processes or numerical
estimates. [AWS's production-access procedure](https://docs.aws.amazon.com/ses/latest/dg/request-production-access.html)
requires acknowledgement of requested email and bounce/complaint handling.

## Exact submission contract after review and authorization

The AWS CLI operation is `sesv2 put-account-details`. The final reviewed JSON
may contain `MailType`, `WebsiteURL`, `ContactLanguage`,
`UseCaseDescription`, `AdditionalContactEmailAddresses`, and
`ProductionAccessEnabled=true`. Prepare the completed JSON in a private
operator directory; do not commit addresses or support correspondence.

Validate the finalized input locally with `--generate-cli-skeleton output`.
Only after explicit submission authorization should the same reviewed input
be passed without that option. The CLI [command reference](https://docs.aws.amazon.com/cli/latest/reference/sesv2/put-account-details.html)
defines both the input fields and the local skeleton-validation behavior.

Approval is asynchronous. Read the account's review details and production
flag afterward; an accepted API request does not prove AWS approval or delivery.
Follow the [remediation runbook](README.md) for the separate IAM plan/apply and
application-delivery acceptance steps.
