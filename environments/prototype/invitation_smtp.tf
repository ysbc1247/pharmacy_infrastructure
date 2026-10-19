variable "invitation_provider" {
  description = "Main invitation transport. SES remains the default; SMTP requires an operator-approved mailbox and separately provisioned credentials."
  type        = string
  default     = "ses"

  validation {
    condition     = contains(["ses", "smtp"], var.invitation_provider)
    error_message = "invitation_provider must be ses or smtp."
  }

  validation {
    condition     = var.invitation_provider != "smtp" || var.domain_name != ""
    error_message = "SMTP cannot be enabled in the no-domain fallback."
  }
}

variable "invitation_ses_send_enabled" {
  description = "Retain the existing main SES send grant during SMTP cutover. Disable only after the SMTP task rollout and delivery acceptance."
  type        = bool
  default     = true

  validation {
    condition     = var.invitation_ses_send_enabled || var.invitation_provider == "smtp"
    error_message = "The SES grant may be retired only when SMTP is selected."
  }
}

variable "invitation_from_address" {
  description = "Operator-approved mailbox address, required for SMTP. SES retains invite@domain_name. This is not a credential."
  type        = string
  default     = ""

  validation {
    condition     = var.invitation_from_address == "" || (var.invitation_from_address == trimspace(var.invitation_from_address) && can(regex("^[^[:space:]@]+@[^[:space:]@]+\\.[^[:space:]@]+$", var.invitation_from_address)))
    error_message = "invitation_from_address must be empty or an email address without whitespace; approved mailbox casing is preserved."
  }

  validation {
    condition     = var.invitation_provider != "smtp" || var.invitation_from_address != ""
    error_message = "SMTP requires the actual approved mailbox sender address."
  }
}

variable "invitation_smtp_host" {
  description = "SMTP provider's DNS hostname, required for SMTP. Do not include a scheme, port, credentials or URL path."
  type        = string
  default     = ""

  validation {
    condition     = var.invitation_smtp_host == "" || (length(var.invitation_smtp_host) <= 253 && can(regex("^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$", var.invitation_smtp_host)))
    error_message = "invitation_smtp_host must be empty or a lowercase DNS hostname."
  }

  validation {
    condition     = var.invitation_provider != "smtp" || var.invitation_smtp_host != ""
    error_message = "SMTP requires the selected mailbox provider's submission host."
  }
}

variable "invitation_smtp_tls_mode" {
  description = "Authenticated SMTP transport: required STARTTLS on 587 or implicit TLS on 465. Plaintext is unsupported."
  type        = string
  default     = "starttls"

  validation {
    condition     = contains(["starttls", "implicit"], var.invitation_smtp_tls_mode)
    error_message = "invitation_smtp_tls_mode must be starttls or implicit."
  }
}

variable "invitation_smtp_port" {
  description = "Optional submission port; null resolves to 587 for STARTTLS or 465 for implicit TLS. Only those matching pairs are allowed."
  type        = number
  default     = null

  validation {
    condition     = var.invitation_smtp_port == null || (var.invitation_smtp_tls_mode == "starttls" && var.invitation_smtp_port == 587) || (var.invitation_smtp_tls_mode == "implicit" && var.invitation_smtp_port == 465)
    error_message = "Use port 587 with starttls or port 465 with implicit, or leave the port null."
  }
}

locals {
  invitation_smtp_enabled = local.custom_domain_enabled && var.invitation_provider == "smtp"
  invitation_smtp_port    = coalesce(var.invitation_smtp_port, var.invitation_smtp_tls_mode == "implicit" ? 465 : 587)

  # References only. Operators provision Standard SecureString values separately.
  # Keep this outside main/runtime, which the UAT maintenance operator can access.
  invitation_smtp_parameter_names = {
    INVITATION_SMTP_USERNAME = "/${local.name}/main/invitation-smtp/SMTP_USERNAME"
    INVITATION_SMTP_PASSWORD = "/${local.name}/main/invitation-smtp/SMTP_PASSWORD"
  }
  invitation_smtp_secrets = local.invitation_smtp_enabled ? [
    for name, path in local.invitation_smtp_parameter_names : {
      name = name, valueFrom = "${local.parameter_arn_prefix}${path}"
    }
  ] : []
}

resource "aws_iam_role_policy" "invitation_smtp_parameters" {
  count = local.invitation_smtp_enabled ? 1 : 0
  name  = "read-main-invitation-smtp"
  role  = aws_iam_role.ecs_execution.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["ssm:GetParameters"]
      Resource = [for secret in local.invitation_smtp_secrets : secret.valueFrom]
    }]
  })
}

output "invitation_smtp_parameter_names" {
  description = "Required operator-created Standard SecureString names when SMTP is selected. Contains references only, never credential values."
  value       = local.invitation_smtp_enabled ? local.invitation_smtp_parameter_names : null
}
