mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["ap-northeast-2a", "ap-northeast-2c"]
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_amplify_app" {
    defaults = {
      default_domain = "mock.amplifyapp.com"
    }
  }

  mock_resource "aws_apigatewayv2_api" {
    defaults = {
      api_endpoint = "https://mock.execute-api.ap-northeast-2.amazonaws.com"
    }
  }

}

mock_provider "aws" {
  alias = "us_east_1"
}

mock_provider "random" {}

variables {
  github_oidc_provider_arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
}

run "aws_endpoints_without_domain_cost" {
  command = plan

  assert {
    condition     = !local.custom_domain_enabled
    error_message = "Custom domains must remain disabled by default."
  }

  assert {
    condition     = length(aws_route53_zone.public) == 0 && length(aws_acm_certificate.api) == 0 && length(aws_acm_certificate.frontend) == 0
    error_message = "The default plan must not create Route 53 or ACM resources."
  }

  assert {
    condition = (
      local.backend_github_oidc_subjects == [
        "repo:ysbc1247/pharmacy_backend:environment:prototype",
        "repo:ysbc1247@106061905/pharmacy_backend@1306590887:environment:prototype"
      ] &&
      local.frontend_github_oidc_subjects == [
        "repo:ysbc1247/pharmacy_frontend:environment:prototype",
        "repo:ysbc1247@106061905/pharmacy_frontend@1306590838:environment:prototype"
      ] &&
      alltrue(concat(
        [for subject in local.backend_github_oidc_subjects : !strcontains(subject, "*")],
        [for subject in local.frontend_github_oidc_subjects : !strcontains(subject, "*")]
      ))
    )
    error_message = "Application deployment roles must trust only exact legacy and immutable GitHub subjects."
  }

  assert {
    condition = (
      contains(local.backend_ecr_repository_actions, "ecr:BatchGetImage") &&
      contains(local.backend_ecr_repository_actions, "ecr:PutImage") &&
      contains(local.backend_ecr_repository_actions, "ecr:DescribeImageScanFindings") &&
      length(local.backend_ecr_repository_actions) == 9
    )
    error_message = "The backend deployment role must support Buildx manifest reads, image publication, and scan enforcement without broad ECR administration."
  }

  assert {
    condition = local.frontend_amplify_resource_suffixes == [
      "",
      "/branches/main",
      "/branches/main/deployments/*",
      "/branches/main/jobs/*"
    ]
    error_message = "The frontend deployment role must authorize only the app, main branch, and their deployment and job resources."
  }

  assert {
    condition     = length(aws_service_discovery_service.backend.health_check_custom_config) == 0
    error_message = "Cloud Map must omit the non-persistent empty custom health configuration so subsequent plans remain replacement-free."
  }

  assert {
    condition = (
      length(aws_amplify_app.web.custom_rule) == 1 &&
      one(aws_amplify_app.web.custom_rule).status == "200" &&
      one(aws_amplify_app.web.custom_rule).target == "/index.html" &&
      strcontains(one(aws_amplify_app.web.custom_rule).source, "css|gif|ico|jpg|jpeg|js|png")
    )
    error_message = "Amplify must return index.html with HTTP 200 for extensionless SPA routes without rewriting static assets."
  }

  assert {
    condition = one([
      for entry in local.backend_environment : entry.value
      if entry.name == "AUTH_PROTOTYPE_ADMIN_SHORTCUT_ENABLED"
    ]) == "true"
    error_message = "The prototype ECS task must explicitly enable the gated admin shortcut."
  }

  assert {
    condition     = aws_ecs_service.backend.enable_execute_command
    error_message = "The backend ECS service must enable ECS Exec for private RDS Session Manager tunnels."
  }

  assert {
    condition = (
      local.backend_readonly_root_filesystem == true &&
      local.rds_tunnel_readonly_root_filesystem == false
    )
    error_message = "The application root filesystem must stay read-only while the ECS Exec tunnel sidecar remains writable."
  }

  assert {
    condition = (
      local.rds_tunnel_container_name == "rds-tunnel" &&
      strcontains(local.rds_tunnel_image, "@sha256:")
    )
    error_message = "The RDS tunnel sidecar must use the stable name and a digest-pinned image."
  }

  assert {
    condition = toset(local.ecs_exec_ssmmessages_actions) == toset([
      "ssmmessages:CreateControlChannel",
      "ssmmessages:CreateDataChannel",
      "ssmmessages:OpenControlChannel",
      "ssmmessages:OpenDataChannel"
    ])
    error_message = "The ECS task role must expose only the four Session Manager message-channel actions required by ECS Exec."
  }

  assert {
    condition     = output.database_name == var.database_name
    error_message = "RDS tunnel clients must receive the configured database name from Terraform."
  }

  assert {
    condition     = output.rds_tunnel_container_name == "rds-tunnel"
    error_message = "RDS tunnel clients must target the dedicated writable sidecar."
  }

  assert {
    condition = (
      aws_ssm_document.session_manager_preferences.name == "SSM-SessionManagerRunShell" &&
      aws_ssm_document.session_manager_preferences.document_type == "Session" &&
      jsondecode(aws_ssm_document.session_manager_preferences.content).inputs.idleSessionTimeout == "60" &&
      jsondecode(aws_ssm_document.session_manager_preferences.content).inputs.maxSessionDuration == "360"
    )
    error_message = "Session Manager must allow a 60-minute idle ceiling and a six-hour maximum session."
  }

  assert {
    condition = (
      output.rds_tunnel_operator_iam_usernames["taechantnc"] == "pharmnote-prototype-rds-tunnel-taechantnc" &&
      aws_iam_group_policy_attachment.rds_tunnel_local_login.policy_arn == "arn:aws:iam::aws:policy/SignInLocalDevelopmentAccess"
    )
    error_message = "The invited teammate must receive a dedicated short-term local-login identity instead of a long-lived access key."
  }

  assert {
    condition = (
      local.rds_tunnel_operator_mfa_condition.variable == "aws:MultiFactorAuthPresent" &&
      local.rds_tunnel_operator_mfa_condition.values == ["true"] &&
      local.rds_tunnel_operator_session_document == "AWS-StartPortForwardingSessionToRemoteHost" &&
      toset(local.rds_tunnel_operator_session_actions) == toset([
        "ssm:StartSession",
        "ssm:TerminateSession",
        "ssmmessages:OpenDataChannel"
      ]) &&
      !contains(local.rds_tunnel_operator_read_actions, "ecs:UpdateService") &&
      !contains(local.rds_tunnel_operator_read_actions, "ecs:ExecuteCommand")
    )
    error_message = "Teammate tunnel access must require MFA, use only the port-forwarding document and database secret, and exclude ECS mutation or shell execution."
  }

}

run "managed_custom_domain" {
  command = plan

  variables {
    domain_name = "example.com"
  }

  assert {
    condition     = local.custom_domain_enabled && local.create_route53_zone
    error_message = "A domain without an existing zone ID must create a hosted zone."
  }

  assert {
    condition     = length(aws_route53_zone.public) == 1 && length(aws_acm_certificate.api) == 1 && length(aws_acm_certificate.frontend) == 1
    error_message = "Custom domains require one hosted zone and the two region-specific certificates."
  }

  assert {
    condition     = output.frontend_url == "https://app.example.com" && output.backend_base_url == "https://api.example.com"
    error_message = "Custom domains must become the public application URLs."
  }
}

run "existing_hosted_zone" {
  command = plan

  variables {
    domain_name     = "example.com"
    route53_zone_id = "Z1234567890"
  }

  assert {
    condition     = local.custom_domain_enabled && !local.create_route53_zone && length(aws_route53_zone.public) == 0
    error_message = "An existing Route 53 zone must be reused instead of duplicated."
  }
}
