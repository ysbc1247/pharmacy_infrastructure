locals {
  uat_repositories = {
    backend  = { name = var.backend_repository, id = var.backend_repository_id }
    frontend = { name = var.frontend_repository, id = var.frontend_repository_id }
  }
}

data "aws_iam_policy_document" "uat_deploy_trust" {
  for_each = var.uat_enabled ? local.uat_repositories : {}
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [var.github_oidc_provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${var.github_owner}/${each.value.name}:environment:uat",
        "repo:${var.github_owner}@${var.github_owner_id}/${each.value.name}@${each.value.id}:environment:uat"
      ]
    }
  }
}

resource "aws_iam_role" "uat_deploy" {
  for_each           = var.uat_enabled ? local.uat_repositories : {}
  name               = "${local.uat_name}-${each.key}-deploy"
  assume_role_policy = data.aws_iam_policy_document.uat_deploy_trust[each.key].json
}

resource "aws_iam_role_policy" "uat_frontend_deploy" {
  count = var.uat_enabled ? 1 : 0
  name  = "deploy-uat-branch-only"
  role  = aws_iam_role.uat_deploy["frontend"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow", Action = ["amplify:CreateDeployment", "amplify:GetJob", "amplify:StartDeployment"],
      Resource = [for suffix in ["/branches/uat", "/branches/uat/deployments/*", "/branches/uat/jobs/*"] : "${aws_amplify_app.web.arn}${suffix}"]
    }]
  })
}

resource "aws_iam_role_policy" "uat_backend_deploy" {
  count = var.uat_enabled ? 1 : 0
  name  = "publish-uat-image-only"
  role  = aws_iam_role.uat_deploy["backend"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = "ecr:GetAuthorizationToken", Resource = "*" },
      { Effect = "Allow", Action = local.backend_ecr_repository_actions, Resource = aws_ecr_repository.backend.arn }
    ]
  })
}

output "uat_deploy_roles" {
  value       = { for name, role in aws_iam_role.uat_deploy : name => role.arn }
  description = "Deploy roles trusted only by the corresponding protected uat GitHub environment."
}
