locals {
  backend_github_oidc_subjects = [
    "repo:${var.github_owner}/${var.backend_repository}:environment:prototype",
    "repo:${var.github_owner}@${var.github_owner_id}/${var.backend_repository}@${var.backend_repository_id}:environment:prototype"
  ]
  frontend_github_oidc_subjects = [
    "repo:${var.github_owner}/${var.frontend_repository}:environment:prototype",
    "repo:${var.github_owner}@${var.github_owner_id}/${var.frontend_repository}@${var.frontend_repository_id}:environment:prototype"
  ]
  backend_ecr_repository_actions = [
    "ecr:BatchCheckLayerAvailability",
    "ecr:BatchGetImage",
    "ecr:CompleteLayerUpload",
    "ecr:DescribeImageScanFindings",
    "ecr:DescribeImages",
    "ecr:GetDownloadUrlForLayer",
    "ecr:InitiateLayerUpload",
    "ecr:PutImage",
    "ecr:UploadLayerPart"
  ]
  frontend_amplify_resource_suffixes = [
    "",
    "/branches/main",
    "/branches/main/deployments/*",
    "/branches/main/jobs/*"
  ]
  frontend_amplify_resources = [for suffix in local.frontend_amplify_resource_suffixes : "${aws_amplify_app.web.arn}${suffix}"]
}

data "aws_iam_policy_document" "backend_deploy_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    effect  = "Allow"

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
      values   = local.backend_github_oidc_subjects
    }
  }
}

resource "aws_iam_role" "backend_deploy" {
  name               = "${local.name}-backend-deploy"
  assume_role_policy = data.aws_iam_policy_document.backend_deploy_trust.json
}

data "aws_iam_policy_document" "backend_deploy" {
  statement {
    sid       = "EcrAuthorization"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid       = "PublishBackendImage"
    actions   = local.backend_ecr_repository_actions
    resources = [aws_ecr_repository.backend.arn]
  }

  statement {
    sid = "RegisterTaskDefinition"
    actions = [
      "ecs:DescribeTaskDefinition",
      "ecs:RegisterTaskDefinition"
    ]
    resources = ["*"]
  }

  statement {
    sid = "DeployBackendService"
    actions = [
      "ecs:DescribeServices",
      "ecs:UpdateService"
    ]
    resources = [aws_ecs_service.backend.arn]
  }

  statement {
    sid       = "PassTaskRoles"
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.ecs_execution.arn, aws_iam_role.ecs_task.arn]
  }
}

resource "aws_iam_role_policy" "backend_deploy" {
  name   = "deploy-backend"
  role   = aws_iam_role.backend_deploy.id
  policy = data.aws_iam_policy_document.backend_deploy.json
}

data "aws_iam_policy_document" "frontend_deploy_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    effect  = "Allow"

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
      values   = local.frontend_github_oidc_subjects
    }
  }
}

resource "aws_iam_role" "frontend_deploy" {
  name               = "${local.name}-frontend-deploy"
  assume_role_policy = data.aws_iam_policy_document.frontend_deploy_trust.json
}

data "aws_iam_policy_document" "frontend_deploy" {
  statement {
    actions = [
      "amplify:CreateDeployment",
      "amplify:GetJob",
      "amplify:StartDeployment"
    ]
    resources = local.frontend_amplify_resources
  }
}

resource "aws_iam_role_policy" "frontend_deploy" {
  name   = "deploy-web"
  role   = aws_iam_role.frontend_deploy.id
  policy = data.aws_iam_policy_document.frontend_deploy.json
}
