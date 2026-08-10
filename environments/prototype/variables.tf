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

variable "github_oidc_provider_arn" {
  description = "OIDC provider ARN produced by the bootstrap stack."
  type        = string
}
