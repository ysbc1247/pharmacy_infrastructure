locals {
  rds_tunnel_operator_group_name = "${local.name}-rds-tunnel-operators"

  rds_tunnel_operator_read_actions = [
    "ecs:DescribeServices",
    "ecs:DescribeTasks",
    "ecs:ListTasks",
    "rds:DescribeDBInstances"
  ]

  rds_tunnel_operator_session_document = "AWS-StartPortForwardingSessionToRemoteHost"
  rds_tunnel_operator_session_actions = [
    "ssm:StartSession",
    "ssm:TerminateSession",
    "ssmmessages:OpenDataChannel"
  ]
  rds_tunnel_operator_mfa_condition = {
    test     = "Bool"
    variable = "aws:MultiFactorAuthPresent"
    values   = ["true"]
  }
}

resource "aws_iam_group" "rds_tunnel_operators" {
  name = local.rds_tunnel_operator_group_name
  path = "/${var.project_name}/${var.environment}/"
}

resource "aws_iam_user" "rds_tunnel_operator" {
  for_each = var.rds_tunnel_operator_usernames

  name          = "${local.name}-rds-tunnel-${each.value}"
  path          = "/${var.project_name}/${var.environment}/operators/"
  force_destroy = false

  tags = {
    AccessPurpose = "Private RDS tunnel"
    GitHubUser    = each.value
  }
}

resource "aws_iam_group_membership" "rds_tunnel_operators" {
  name  = local.rds_tunnel_operator_group_name
  group = aws_iam_group.rds_tunnel_operators.name
  users = [for operator in aws_iam_user.rds_tunnel_operator : operator.name]
}

resource "aws_iam_group_policy_attachment" "rds_tunnel_local_login" {
  group      = aws_iam_group.rds_tunnel_operators.name
  policy_arn = "arn:aws:iam::aws:policy/SignInLocalDevelopmentAccess"
}

data "aws_iam_policy_document" "rds_tunnel_operator_self_service" {
  statement {
    sid = "ViewOwnCredentialRequirements"
    actions = [
      "iam:GetAccountPasswordPolicy",
      "iam:GetAccountSummary",
      "iam:ListAccountAliases",
      "iam:ListVirtualMFADevices"
    ]
    resources = ["*"]
  }

  statement {
    sid = "ManageOwnPassword"
    actions = [
      "iam:ChangePassword",
      "iam:GetUser"
    ]
    resources = ["arn:aws:iam::*:user/${var.project_name}/${var.environment}/operators/$${aws:username}"]
  }

  statement {
    sid = "CreateOwnVirtualMFADevice"
    actions = [
      "iam:CreateVirtualMFADevice",
      "iam:DeleteVirtualMFADevice"
    ]
    resources = ["arn:aws:iam::*:mfa/$${aws:username}"]
  }

  statement {
    sid = "ManageOwnUserMFA"
    actions = [
      "iam:DeactivateMFADevice",
      "iam:EnableMFADevice",
      "iam:ListMFADevices",
      "iam:ResyncMFADevice"
    ]
    resources = ["arn:aws:iam::*:user/${var.project_name}/${var.environment}/operators/$${aws:username}"]
  }
}

resource "aws_iam_group_policy" "rds_tunnel_operator_self_service" {
  name   = "self-manage-password-and-mfa"
  group  = aws_iam_group.rds_tunnel_operators.name
  policy = data.aws_iam_policy_document.rds_tunnel_operator_self_service.json
}

data "aws_iam_policy_document" "rds_tunnel_operator_access" {
  statement {
    sid       = "DiscoverTunnelResources"
    actions   = local.rds_tunnel_operator_read_actions
    resources = ["*"]

    condition {
      test     = local.rds_tunnel_operator_mfa_condition.test
      variable = local.rds_tunnel_operator_mfa_condition.variable
      values   = local.rds_tunnel_operator_mfa_condition.values
    }
  }

  statement {
    sid       = "ReadDatabaseCredential"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.backend.arn]

    condition {
      test     = local.rds_tunnel_operator_mfa_condition.test
      variable = local.rds_tunnel_operator_mfa_condition.variable
      values   = local.rds_tunnel_operator_mfa_condition.values
    }
  }

  statement {
    sid     = "StartTunnelSession"
    actions = [local.rds_tunnel_operator_session_actions[0]]
    resources = [
      "arn:aws:ecs:${var.aws_region}:*:task/${local.name}/*",
      "arn:aws:ssm:${var.aws_region}::document/${local.rds_tunnel_operator_session_document}"
    ]

    condition {
      test     = local.rds_tunnel_operator_mfa_condition.test
      variable = local.rds_tunnel_operator_mfa_condition.variable
      values   = local.rds_tunnel_operator_mfa_condition.values
    }
  }

  statement {
    sid = "UseOwnTunnelSession"
    actions = [
      local.rds_tunnel_operator_session_actions[1],
      local.rds_tunnel_operator_session_actions[2]
    ]
    resources = ["arn:aws:ssm:*:*:session/$${aws:userid}-*"]

    condition {
      test     = local.rds_tunnel_operator_mfa_condition.test
      variable = local.rds_tunnel_operator_mfa_condition.variable
      values   = local.rds_tunnel_operator_mfa_condition.values
    }
  }
}

resource "aws_iam_group_policy" "rds_tunnel_operator_access" {
  name   = "use-private-rds-tunnel"
  group  = aws_iam_group.rds_tunnel_operators.name
  policy = data.aws_iam_policy_document.rds_tunnel_operator_access.json
}
