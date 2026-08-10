output "state_bucket_name" {
  description = "S3 bucket used by the prototype Terraform backend."
  value       = aws_s3_bucket.terraform_state.id
}

output "github_oidc_provider_arn" {
  description = "GitHub Actions OIDC provider shared by deployment roles."
  value       = aws_iam_openid_connect_provider.github_actions.arn
}

output "terraform_github_role_arn" {
  description = "Role used by protected infrastructure GitHub environments."
  value       = aws_iam_role.terraform_github_actions.arn
}

output "state_kms_key_arn" {
  description = "KMS key used to encrypt Terraform state."
  value       = aws_kms_key.terraform_state.arn
}
