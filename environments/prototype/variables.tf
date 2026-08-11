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

variable "backend_repository" {
  description = "GitHub repository that may deploy the backend."
  type        = string
  default     = "pharmacy_backend"
}

variable "frontend_repository" {
  description = "GitHub repository that may deploy the web application."
  type        = string
  default     = "pharmacy_frontend"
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
  description = "Optional registered root domain. Leave empty to use the AWS-provided endpoints without Route 53 or ACM resources."
  type        = string
  default     = ""

  validation {
    condition     = var.domain_name == "" || (can(regex("^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$", var.domain_name)) && !endswith(var.domain_name, "."))
    error_message = "domain_name must be empty or a lowercase registered domain without a trailing dot."
  }
}

variable "route53_zone_id" {
  description = "Optional existing public hosted zone ID for domain_name. Leave empty to let Terraform create and protect a new hosted zone."
  type        = string
  default     = ""

  validation {
    condition     = var.route53_zone_id == "" || can(regex("^Z[A-Z0-9]+$", var.route53_zone_id))
    error_message = "route53_zone_id must be empty or a Route 53 hosted zone ID beginning with Z."
  }
}

variable "frontend_subdomain" {
  description = "Frontend label created below domain_name."
  type        = string
  default     = "app"

  validation {
    condition     = can(regex("^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$", var.frontend_subdomain))
    error_message = "frontend_subdomain must be a valid lowercase DNS label."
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
