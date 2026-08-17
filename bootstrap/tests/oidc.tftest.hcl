mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

mock_provider "tls" {
  mock_data "tls_certificate" {
    defaults = {
      certificates = [
        {
          sha1_fingerprint = "0123456789abcdef0123456789abcdef01234567"
        }
      ]
    }
  }
}

variables {
  state_bucket_name = "pharmnote-test-terraform-state"
}

run "create_provider_when_absent" {
  command = plan

  variables {
    github_oidc_provider_arn = ""
  }

  assert {
    condition     = local.create_github_oidc_provider && length(aws_iam_openid_connect_provider.github_actions) == 1
    error_message = "Bootstrap must create the GitHub OIDC provider when no existing ARN is supplied."
  }
}

run "reuse_account_provider" {
  command = plan

  variables {
    github_oidc_provider_arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
  }

  assert {
    condition     = !local.create_github_oidc_provider && length(aws_iam_openid_connect_provider.github_actions) == 0
    error_message = "Bootstrap must not duplicate an existing account-wide GitHub OIDC provider."
  }

  assert {
    condition     = output.github_oidc_provider_arn == var.github_oidc_provider_arn
    error_message = "The shared provider ARN must remain available to downstream role configuration."
  }

  assert {
    condition = (
      length(local.infrastructure_github_oidc_subjects) == 4 &&
      contains(local.infrastructure_github_oidc_subjects, "repo:ysbc1247/pharmacy_infrastructure:environment:prototype") &&
      contains(local.infrastructure_github_oidc_subjects, "repo:ysbc1247@106061905/pharmacy_infrastructure@1329447224:environment:prototype") &&
      alltrue([for subject in local.infrastructure_github_oidc_subjects : !strcontains(subject, "*")])
    )
    error_message = "Infrastructure trust must allow exact legacy and immutable GitHub subjects without wildcard IDs."
  }

  assert {
    condition = (
      contains(local.rds_tunnel_operator_group_actions, "iam:CreateGroup") &&
      contains(local.rds_tunnel_operator_group_actions, "iam:PutGroupPolicy") &&
      contains(local.rds_tunnel_operator_group_actions, "iam:AttachGroupPolicy") &&
      contains(local.rds_tunnel_operator_user_actions, "iam:CreateUser") &&
      contains(local.rds_tunnel_operator_user_actions, "iam:TagUser") &&
      !contains(local.rds_tunnel_operator_user_actions, "iam:CreateAccessKey") &&
      !contains(local.rds_tunnel_operator_group_actions, "iam:AttachRolePolicy")
    )
    error_message = "The Terraform role must manage only the scoped tunnel operator user/group lifecycle and must not create access keys or expand role attachments."
  }
}
