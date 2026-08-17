locals {
  create_github_oidc_provider = var.github_oidc_provider_arn == ""
  github_oidc_provider_arn = local.create_github_oidc_provider ? (
    aws_iam_openid_connect_provider.github_actions[0].arn
  ) : var.github_oidc_provider_arn
  infrastructure_github_oidc_subjects = [
    "repo:${var.github_owner}/${var.infrastructure_repository}:environment:prototype",
    "repo:${var.github_owner}/${var.infrastructure_repository}:environment:prototype-apply",
    "repo:${var.github_owner}@${var.github_owner_id}/${var.infrastructure_repository}@${var.infrastructure_repository_id}:environment:prototype",
    "repo:${var.github_owner}@${var.github_owner_id}/${var.infrastructure_repository}@${var.infrastructure_repository_id}:environment:prototype-apply"
  ]
  rds_tunnel_operator_group_actions = [
    "iam:AddUserToGroup",
    "iam:AttachGroupPolicy",
    "iam:CreateGroup",
    "iam:DeleteGroup",
    "iam:DeleteGroupPolicy",
    "iam:DetachGroupPolicy",
    "iam:GetGroup",
    "iam:GetGroupPolicy",
    "iam:ListAttachedGroupPolicies",
    "iam:ListGroupPolicies",
    "iam:PutGroupPolicy",
    "iam:RemoveUserFromGroup",
    "iam:UpdateGroup"
  ]
  rds_tunnel_operator_user_actions = [
    "iam:CreateUser",
    "iam:DeleteUser",
    "iam:GetUser",
    "iam:ListGroupsForUser",
    "iam:TagUser",
    "iam:UntagUser",
    "iam:UpdateUser"
  ]
}

data "tls_certificate" "github_actions" {
  count = local.create_github_oidc_provider ? 1 : 0
  url   = "https://token.actions.githubusercontent.com"
}

resource "aws_s3_bucket" "terraform_state" {
  bucket = var.state_bucket_name

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_key" "terraform_state" {
  description             = "Encrypts PharmNote Terraform state"
  deletion_window_in_days = 30
  enable_key_rotation     = true

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "terraform_state" {
  name          = "alias/${var.project_name}-terraform-state"
  target_key_id = aws_kms_key.terraform_state.key_id
}

resource "aws_s3_bucket_versioning" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  rule {
    apply_server_side_encryption_by_default {
      kms_master_key_id = aws_kms_key.terraform_state.arn
      sse_algorithm     = "aws:kms"
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "terraform_state_tls" {
  bucket = aws_s3_bucket.terraform_state.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.terraform_state.arn,
          "${aws_s3_bucket.terraform_state.arn}/*"
        ]
        Condition = {
          Bool = { "aws:SecureTransport" = "false" }
        }
      }
    ]
  })
}

resource "aws_iam_openid_connect_provider" "github_actions" {
  count           = local.create_github_oidc_provider ? 1 : 0
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [data.tls_certificate.github_actions[0].certificates[0].sha1_fingerprint]
}

data "aws_iam_policy_document" "infrastructure_oidc_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    effect  = "Allow"

    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.infrastructure_github_oidc_subjects
    }
  }
}

resource "aws_iam_role" "terraform_github_actions" {
  name               = "${var.project_name}-prototype-terraform-github"
  assume_role_policy = data.aws_iam_policy_document.infrastructure_oidc_trust.json
  description        = "Short-lived role for protected PharmNote Terraform GitHub environments."
}

resource "aws_iam_role_policy_attachment" "terraform_power_user" {
  role       = aws_iam_role.terraform_github_actions.name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}

data "aws_iam_policy_document" "terraform_iam_management" {
  statement {
    sid = "ManagePharmNoteRoles"
    actions = [
      "iam:AttachRolePolicy",
      "iam:CreatePolicy",
      "iam:CreatePolicyVersion",
      "iam:CreateRole",
      "iam:DeletePolicy",
      "iam:DeletePolicyVersion",
      "iam:DeleteRole",
      "iam:DeleteRolePolicy",
      "iam:DetachRolePolicy",
      "iam:GetPolicy",
      "iam:GetPolicyVersion",
      "iam:GetRole",
      "iam:GetRolePolicy",
      "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole",
      "iam:ListPolicyVersions",
      "iam:ListRolePolicies",
      "iam:PassRole",
      "iam:PutRolePolicy",
      "iam:TagPolicy",
      "iam:TagRole",
      "iam:UntagPolicy",
      "iam:UntagRole",
      "iam:UpdateAssumeRolePolicy"
    ]
    resources = [
      "arn:aws:iam::*:role/${var.project_name}-prototype-*",
      "arn:aws:iam::*:policy/${var.project_name}-prototype-*"
    ]
  }

  statement {
    sid       = "ManageRdsTunnelOperatorGroup"
    actions   = local.rds_tunnel_operator_group_actions
    resources = ["arn:aws:iam::*:group/${var.project_name}/prototype/${var.project_name}-prototype-rds-tunnel-operators"]
  }

  statement {
    sid       = "ManageRdsTunnelOperatorUsers"
    actions   = local.rds_tunnel_operator_user_actions
    resources = ["arn:aws:iam::*:user/${var.project_name}/prototype/operators/${var.project_name}-prototype-rds-tunnel-*"]
  }

  statement {
    sid       = "CreateRequiredServiceLinkedRoles"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["arn:aws:iam::*:role/aws-service-role/*"]

    condition {
      test     = "StringEquals"
      variable = "iam:AWSServiceName"
      values = [
        "ecs.amazonaws.com",
        "elasticfilesystem.amazonaws.com",
        "elasticloadbalancing.amazonaws.com",
        "ops.apigateway.amazonaws.com",
        "rds.amazonaws.com"
      ]
    }
  }
}

resource "aws_iam_role_policy" "terraform_iam_management" {
  name   = "${var.project_name}-prototype-iam-management"
  role   = aws_iam_role.terraform_github_actions.id
  policy = data.aws_iam_policy_document.terraform_iam_management.json
}

data "aws_iam_policy_document" "terraform_state_access" {
  statement {
    sid = "ListStateBucket"
    actions = [
      "s3:GetBucketLocation",
      "s3:ListBucket"
    ]
    resources = [aws_s3_bucket.terraform_state.arn]
  }

  statement {
    sid = "ManagePrototypeState"
    actions = [
      "s3:DeleteObject",
      "s3:GetObject",
      "s3:PutObject"
    ]
    resources = ["${aws_s3_bucket.terraform_state.arn}/prototype/*"]
  }

  statement {
    sid = "UseStateEncryptionKey"
    actions = [
      "kms:Decrypt",
      "kms:DescribeKey",
      "kms:Encrypt",
      "kms:GenerateDataKey"
    ]
    resources = [aws_kms_key.terraform_state.arn]
  }
}

resource "aws_iam_role_policy" "terraform_state_access" {
  name   = "${var.project_name}-prototype-state-access"
  role   = aws_iam_role.terraform_github_actions.id
  policy = data.aws_iam_policy_document.terraform_state_access.json
}
