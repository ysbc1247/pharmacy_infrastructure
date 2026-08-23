data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  name = "${var.project_name}-${var.environment}"

  custom_domain_enabled = var.domain_name != ""
  create_route53_zone   = local.custom_domain_enabled && var.route53_zone_id == ""
  route53_zone_id       = var.route53_zone_id != "" ? var.route53_zone_id : try(aws_route53_zone.public[0].zone_id, "")
  frontend_domain_name = local.custom_domain_enabled ? (
    var.frontend_subdomain != "" ? "${var.frontend_subdomain}.${var.domain_name}" : var.domain_name
  ) : ""
  tenant_frontend_domain_name = local.custom_domain_enabled && var.tenant_frontend_subdomain != "" ? (
    "${var.tenant_frontend_subdomain}.${var.domain_name}"
  ) : ""
  api_domain_name      = local.custom_domain_enabled ? "${var.api_subdomain}.${var.domain_name}" : ""
  managed_frontend_url = "https://${aws_amplify_branch.main.branch_name}.${aws_amplify_app.web.default_domain}"
  frontend_url         = local.custom_domain_enabled ? "https://${local.frontend_domain_name}" : local.managed_frontend_url
  tenant_frontend_url  = local.tenant_frontend_domain_name != "" ? "https://${local.tenant_frontend_domain_name}" : ""
  frontend_origins = local.custom_domain_enabled ? concat(
    [local.managed_frontend_url, local.frontend_url],
    local.tenant_frontend_url != "" ? [local.tenant_frontend_url] : [],
  ) : [local.managed_frontend_url]
  backend_url = local.custom_domain_enabled ? "https://${local.api_domain_name}" : aws_apigatewayv2_api.backend.api_endpoint

  availability_zones   = slice(data.aws_availability_zones.available.names, 0, 2)
  public_subnet_cidrs  = ["10.42.0.0/24", "10.42.1.0/24"]
  private_subnet_cidrs = ["10.42.10.0/24", "10.42.11.0/24"]

  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}
