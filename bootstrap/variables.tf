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
