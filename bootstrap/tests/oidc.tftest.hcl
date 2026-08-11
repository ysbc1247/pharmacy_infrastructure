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
}
