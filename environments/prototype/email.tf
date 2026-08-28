locals {
  invitation_from_address     = local.custom_domain_enabled ? "invite@${var.domain_name}" : ""
  invitation_mail_from_domain = local.custom_domain_enabled ? "bounce.${var.domain_name}" : ""
  invitation_activation_url = local.custom_domain_enabled ? (
    local.tenant_frontend_url != "" ? "${local.tenant_frontend_url}/activate" : "${local.frontend_url}/activate"
  ) : ""
}

resource "aws_sesv2_email_identity" "invitation" {
  count = local.custom_domain_enabled ? 1 : 0

  email_identity = var.domain_name

  dkim_signing_attributes {
    next_signing_key_length = "RSA_2048_BIT"
  }

  tags = local.common_tags
}

resource "aws_sesv2_email_identity_mail_from_attributes" "invitation" {
  count = local.custom_domain_enabled ? 1 : 0

  email_identity         = aws_sesv2_email_identity.invitation[0].email_identity
  mail_from_domain       = local.invitation_mail_from_domain
  behavior_on_mx_failure = "REJECT_MESSAGE"
}

resource "aws_route53_record" "invitation_dkim" {
  count = local.custom_domain_enabled ? 3 : 0

  zone_id = local.route53_zone_id
  name    = "${aws_sesv2_email_identity.invitation[0].dkim_signing_attributes[0].tokens[count.index]}._domainkey.${var.domain_name}"
  type    = "CNAME"
  ttl     = 300
  records = ["${aws_sesv2_email_identity.invitation[0].dkim_signing_attributes[0].tokens[count.index]}.dkim.amazonses.com"]
}

resource "aws_route53_record" "invitation_mail_from_mx" {
  count = local.custom_domain_enabled ? 1 : 0

  zone_id = local.route53_zone_id
  name    = local.invitation_mail_from_domain
  type    = "MX"
  ttl     = 300
  records = ["10 feedback-smtp.${var.aws_region}.amazonses.com"]
}

resource "aws_route53_record" "invitation_mail_from_spf" {
  count = local.custom_domain_enabled ? 1 : 0

  zone_id = local.route53_zone_id
  name    = local.invitation_mail_from_domain
  type    = "TXT"
  ttl     = 300
  records = ["v=spf1 include:amazonses.com ~all"]
}

resource "aws_route53_record" "invitation_dmarc" {
  count = local.custom_domain_enabled ? 1 : 0

  zone_id = local.route53_zone_id
  name    = "_dmarc.${var.domain_name}"
  type    = "TXT"
  ttl     = 300
  records = ["v=DMARC1; p=none; adkim=r; aspf=r"]
}

data "aws_iam_policy_document" "ecs_ses_send" {
  count = local.custom_domain_enabled ? 1 : 0

  statement {
    actions   = ["ses:SendEmail"]
    resources = [aws_sesv2_email_identity.invitation[0].arn]
  }
}

resource "aws_iam_role_policy" "ecs_ses_send" {
  count = local.custom_domain_enabled ? 1 : 0

  name   = "send-invitation-email"
  role   = aws_iam_role.ecs_task.id
  policy = data.aws_iam_policy_document.ecs_ses_send[0].json
}
