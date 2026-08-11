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

variable "infrastructure_repository" {
  description = "GitHub repository allowed to plan and apply infrastructure."
  type        = string
  default     = "pharmacy_infrastructure"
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
