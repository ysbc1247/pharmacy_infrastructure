variable "aws_region" {
  description = "AWS region used by the prototype."
  type        = string
  default     = "ap-northeast-2"
}

variable "project_name" {
  description = "Stable name prefix for PharmNote resources."
  type        = string
  default     = "pharmnote"
}

variable "state_bucket_name" {
  description = "Globally unique S3 bucket name for Terraform state."
  type        = string

  validation {
    condition     = length(var.state_bucket_name) >= 3 && length(var.state_bucket_name) <= 63
    error_message = "state_bucket_name must be a valid S3-length bucket name."
  }
}

variable "github_owner" {
  description = "GitHub organization or user that owns the private repositories."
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

variable "infrastructure_repository" {
  description = "GitHub repository allowed to plan and apply infrastructure."
  type        = string
  default     = "pharmacy_infrastructure"
}

variable "infrastructure_repository_id" {
  description = "Immutable GitHub numeric ID for infrastructure_repository."
  type        = string
  default     = "1329447224"

  validation {
    condition     = can(regex("^[0-9]+$", var.infrastructure_repository_id))
    error_message = "infrastructure_repository_id must be a GitHub numeric repository ID."
  }
}

variable "github_oidc_provider_arn" {
  description = "Existing account-wide GitHub Actions OIDC provider ARN. Leave empty only when bootstrap should create it."
  type        = string
  default     = ""

  validation {
    condition = (
      var.github_oidc_provider_arn == "" ||
      can(regex("^arn:aws:iam::[0-9]{12}:oidc-provider/token\\.actions\\.githubusercontent\\.com$", var.github_oidc_provider_arn))
    )
    error_message = "github_oidc_provider_arn must be empty or the account GitHub Actions OIDC provider ARN."
  }
}
