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

output "backend_base_url" {
  description = "Public prototype API base URL."
  value       = aws_apigatewayv2_api.backend.api_endpoint
}

output "backend_health_url" {
  description = "Readiness URL used after backend deployments."
  value       = "${aws_apigatewayv2_api.backend.api_endpoint}/actuator/health/readiness"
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
  description = "Public Amplify URL for the prototype web application."
  value       = "https://${aws_amplify_branch.main.branch_name}.${aws_amplify_app.web.default_domain}"
}

output "mobile_api_base_url" {
  description = "EXPO_PUBLIC_API_BASE_URL for EAS builds and updates."
  value       = aws_apigatewayv2_api.backend.api_endpoint
}
