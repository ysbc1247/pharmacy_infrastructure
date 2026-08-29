variable "aws_region" {
  description = "AWS region for all prototype resources."
  type        = string
  default     = "ap-northeast-2"
}

variable "project_name" {
  description = "Stable prefix for resource names."
  type        = string
  default     = "pharmnote"
}

variable "environment" {
  description = "Deployment environment name."
  type        = string
  default     = "prototype"
}

variable "vpc_cidr" {
  description = "CIDR range for the prototype VPC."
  type        = string
  default     = "10.42.0.0/16"
}

variable "github_owner" {
  description = "GitHub organization or user that owns the application repositories."
  type        = string
  default     = "ysbc1247"
}

variable "github_owner_id" {
  description = "Immutable GitHub numeric ID for github_owner."
  type        = string
  default     = "106061905"

  validation {
    condition     = can(regex("^[0-9]+$", var.github_owner_id))
    error_message = "github_owner_id must be a GitHub numeric account ID."
  }
}

variable "github_oidc_provider_arn" {
  description = "OIDC provider ARN produced by the bootstrap stack."
  type        = string
}

variable "backend_repository" {
  description = "GitHub repository that may deploy the backend."
  type        = string
  default     = "pharmacy_backend"
}

variable "backend_repository_id" {
  description = "Immutable GitHub numeric ID for backend_repository."
  type        = string
  default     = "1306590887"

  validation {
    condition     = can(regex("^[0-9]+$", var.backend_repository_id))
    error_message = "backend_repository_id must be a GitHub numeric repository ID."
  }
}

variable "frontend_repository" {
  description = "GitHub repository that may deploy the web application."
  type        = string
  default     = "pharmacy_frontend"
}

variable "frontend_repository_id" {
  description = "Immutable GitHub numeric ID for frontend_repository."
  type        = string
  default     = "1306590838"

  validation {
    condition     = can(regex("^[0-9]+$", var.frontend_repository_id))
    error_message = "frontend_repository_id must be a GitHub numeric repository ID."
  }
}

variable "database_name" {
  description = "PostgreSQL database name."
  type        = string
  default     = "pharmnote"
}

variable "database_username" {
  description = "PostgreSQL administrator username stored in Secrets Manager."
  type        = string
  default     = "pharmnote_app"
}

variable "rds_tunnel_operator_usernames" {
  description = "GitHub usernames receiving dedicated IAM users for MFA-gated private RDS tunnel access. Login profiles are bootstrapped out of band so passwords never enter Terraform state."
  type        = set(string)
  default     = ["taechantnc"]

  validation {
    condition = alltrue([
      for username in var.rds_tunnel_operator_usernames : can(regex("^[a-z0-9](?:[a-z0-9-]{0,37}[a-z0-9])?$", username))
    ])
    error_message = "Each RDS tunnel operator username must be a lowercase GitHub-style identifier up to 39 characters."
  }
}

variable "database_instance_class" {
  description = "Minimal RDS instance class for the prototype."
  type        = string
  default     = "db.t4g.micro"
}

variable "database_allocated_storage" {
  description = "Initial RDS storage in GiB."
  type        = number
  default     = 20
}

variable "domain_name" {
  description = "Registered root domain for the prototype. Set empty only to fall back to the AWS-provided endpoints without Route 53 or ACM resources."
  type        = string
  default     = "pharm-note.com"

  validation {
    condition     = var.domain_name == "" || (can(regex("^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$", var.domain_name)) && !endswith(var.domain_name, "."))
    error_message = "domain_name must be empty or a lowercase registered domain without a trailing dot."
  }
}

variable "route53_zone_id" {
  description = "Existing public hosted zone ID for domain_name. For pharm-note.com, set the zone created by Route 53 Domains before apply; an empty value creates a zone only for an externally registered override."
  type        = string
  default     = ""

  validation {
    condition     = var.route53_zone_id == "" || can(regex("^Z[A-Z0-9]+$", var.route53_zone_id))
    error_message = "route53_zone_id must be empty or a Route 53 hosted zone ID beginning with Z."
  }
}

variable "invitation_sandbox_recipient_addresses" {
  description = "Canonical verified recipient email addresses allowed while SES remains sandboxed. Leave empty after production access is enabled."
  type        = set(string)
  default     = []

  validation {
    condition = alltrue([
      for address in var.invitation_sandbox_recipient_addresses :
      address == lower(trimspace(address)) && can(regex("^[^[:space:]@]+@[^[:space:]@]+\\.[^[:space:]@]+$", address))
    ])
    error_message = "invitation_sandbox_recipient_addresses must contain canonical lowercase email addresses."
  }
}

variable "frontend_subdomain" {
  description = "Optional frontend label below domain_name. Leave empty to serve the web application at the zone apex."
  type        = string
  default     = ""

  validation {
    condition     = var.frontend_subdomain == "" || can(regex("^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$", var.frontend_subdomain))
    error_message = "frontend_subdomain must be empty or a valid lowercase DNS label."
  }
}

variable "tenant_frontend_subdomain" {
  description = "Company-specific frontend label routed to the main Amplify branch in addition to the canonical frontend domain."
  type        = string
  default     = "dapharm"

  validation {
    condition     = var.tenant_frontend_subdomain == "" || can(regex("^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$", var.tenant_frontend_subdomain))
    error_message = "tenant_frontend_subdomain must be empty or a valid lowercase DNS label."
  }
}

variable "api_subdomain" {
  description = "API label created below domain_name."
  type        = string
  default     = "api"

  validation {
    condition     = can(regex("^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$", var.api_subdomain))
    error_message = "api_subdomain must be a valid lowercase DNS label."
  }
}
