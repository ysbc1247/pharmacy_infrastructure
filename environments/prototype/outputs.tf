output "aws_region" {
  description = "AWS region containing the prototype."
  value       = var.aws_region
}

output "vpc_id" {
  description = "Prototype VPC identifier."
  value       = aws_vpc.main.id
}

output "public_subnet_ids" {
  description = "Public subnet identifiers used by ALB and Fargate."
  value       = values(aws_subnet.public)[*].id
}

output "ecr_repository_name" {
  description = "Backend image repository name for GitHub Actions."
  value       = aws_ecr_repository.backend.name
}

output "ecr_repository_url" {
  description = "Backend image repository URL."
  value       = aws_ecr_repository.backend.repository_url
}
