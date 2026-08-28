output "aws_region" {
  description = "AWS region containing the prototype."
  value       = var.aws_region
}

output "vpc_id" {
  description = "Prototype VPC identifier."
  value       = aws_vpc.main.id
}

output "public_subnet_ids" {
  description = "Public subnet identifiers used by Fargate tasks for low-cost internet egress."
  value       = values(aws_subnet.public)[*].id
}

output "private_subnet_ids" {
  description = "Private subnet identifiers used by the VPC Link, RDS, and EFS."
  value       = values(aws_subnet.private)[*].id
}

output "ecr_repository_name" {
  description = "Backend image repository name for GitHub Actions."
  value       = aws_ecr_repository.backend.name
}

output "ecr_repository_url" {
  description = "Backend image repository URL."
  value       = aws_ecr_repository.backend.repository_url
}

output "backend_deploy_role_arn" {
  description = "AWS_ROLE_ARN for the backend prototype GitHub environment."
  value       = aws_iam_role.backend_deploy.arn
}

output "ecs_cluster_name" {
  description = "ECS_CLUSTER for the backend deployment workflow."
  value       = aws_ecs_cluster.main.name
}

output "ecs_service_name" {
  description = "ECS_SERVICE for the backend deployment workflow."
  value       = aws_ecs_service.backend.name
}

output "ecs_task_family" {
  description = "ECS_TASK_FAMILY for the backend deployment workflow."
  value       = aws_ecs_task_definition.backend.family
}

output "ecs_container_name" {
  description = "ECS_CONTAINER_NAME for the backend deployment workflow."
  value       = "backend"
}

output "rds_tunnel_container_name" {
  description = "Writable sidecar container used only as the ECS Exec target for private RDS tunnels."
  value       = local.rds_tunnel_container_name
}

output "rds_tunnel_operator_iam_usernames" {
  description = "Dedicated IAM usernames allowed to authenticate locally and use the private RDS tunnel after MFA enrollment."
  value       = { for github_user, operator in aws_iam_user.rds_tunnel_operator : github_user => operator.name }
}

output "database_endpoint" {
  description = "Private RDS PostgreSQL endpoint consumed through the approved ECS Session Manager tunnel."
  value       = aws_db_instance.postgres.address
}

output "database_name" {
  description = "Prototype PostgreSQL database name."
  value       = var.database_name
}

output "database_secret_arn" {
  description = "Secrets Manager ARN containing the prototype database username and password."
  value       = aws_secretsmanager_secret.backend.arn
}

output "backend_base_url" {
  description = "Public prototype API base URL."
  value       = local.backend_url
}

output "backend_health_url" {
  description = "Readiness URL used after backend deployments."
  value       = "${local.backend_url}/actuator/health/readiness"
}

output "frontend_deploy_role_arn" {
  description = "AWS_ROLE_ARN for the frontend prototype GitHub environment."
  value       = aws_iam_role.frontend_deploy.arn
}

output "amplify_app_id" {
  description = "AMPLIFY_APP_ID for the frontend deployment workflow."
  value       = aws_amplify_app.web.id
}

output "amplify_branch_name" {
  description = "AMPLIFY_BRANCH for the frontend deployment workflow."
  value       = aws_amplify_branch.main.branch_name
}

output "frontend_url" {
  description = "Public web URL, using the custom domain when configured and the Amplify domain otherwise."
  value       = local.frontend_url
}

output "tenant_frontend_url" {
  description = "Company-specific web URL routed to the main Amplify branch, or null when it is disabled."
  value       = local.tenant_frontend_url != "" ? local.tenant_frontend_url : null
}

output "mobile_api_base_url" {
  description = "EXPO_PUBLIC_API_BASE_URL for EAS builds and updates."
  value       = local.backend_url
}

output "route53_hosted_zone_id" {
  description = "Route 53 hosted zone used for custom domains, or null when custom domains are disabled."
  value       = local.custom_domain_enabled ? local.route53_zone_id : null
}

output "route53_name_servers" {
  description = "Name servers to delegate at the registrar when Terraform creates the hosted zone."
  value       = local.create_route53_zone ? aws_route53_zone.public[0].name_servers : null
}

output "frontend_certificate_arn" {
  description = "ACM certificate used by Amplify in us-east-1, or null when custom domains are disabled."
  value       = local.custom_domain_enabled ? aws_acm_certificate.frontend[0].arn : null
}

output "api_certificate_arn" {
  description = "Regional ACM certificate used by API Gateway, or null when custom domains are disabled."
  value       = local.custom_domain_enabled ? aws_acm_certificate.api[0].arn : null
}

output "invitation_email_identity_arn" {
  description = "SES domain identity allowed to send activation invitations, or null when custom domains are disabled."
  value       = local.custom_domain_enabled ? aws_sesv2_email_identity.invitation[0].arn : null
}

output "invitation_from_address" {
  description = "Verified From address configured for account activation invitations, or null when email is disabled."
  value       = local.invitation_from_address != "" ? local.invitation_from_address : null
}

output "invitation_activation_url" {
  description = "Browser activation endpoint injected into the backend task, or null when email is disabled."
  value       = local.invitation_activation_url != "" ? local.invitation_activation_url : null
}
