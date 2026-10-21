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

  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }

  mock_resource "aws_amplify_app" {
    override_during = plan
    defaults = {
      default_domain = "mock.amplifyapp.com"
    }
  }

  mock_resource "aws_ecr_repository" {
    override_during = plan
    defaults = {
      arn            = "arn:aws:ecr:ap-northeast-2:123456789012:repository/mock"
      repository_url = "123456789012.dkr.ecr.ap-northeast-2.amazonaws.com/mock"
    }
  }
  mock_resource "aws_db_instance" {
    override_during = plan
    defaults        = { address = "mock.rds.amazonaws.com" }
  }
  mock_resource "aws_secretsmanager_secret" {
    override_during = plan
    defaults        = { arn = "arn:aws:secretsmanager:ap-northeast-2:123456789012:secret:backend-mock" }
  }
  mock_resource "aws_efs_file_system" {
    override_during = plan
    defaults        = { arn = "arn:aws:elasticfilesystem:ap-northeast-2:123456789012:file-system/fs-mock" }
  }
  mock_resource "aws_efs_access_point" {
    override_during = plan
    defaults        = { arn = "arn:aws:elasticfilesystem:ap-northeast-2:123456789012:access-point/fsap-mock" }
  }
  mock_resource "aws_iam_role" {
    override_during = plan
    defaults        = { arn = "arn:aws:iam::123456789012:role/mock" }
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
  github_oidc_provider_arn               = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
  invitation_sandbox_recipient_addresses = ["qa-recipient@example.com"]
}

run "aws_endpoints_without_domain_cost" {
  command = plan


  variables {
    domain_name = ""
  }

  assert {
    condition     = aws_ecs_task_definition.backend.cpu == "512" && aws_ecs_task_definition.backend.memory == "2048"
    error_message = "Main must retain its approved 0.5 vCPU/2 GiB capacity when UAT is absent."
  }

  assert {
    condition     = !local.custom_domain_enabled
    error_message = "An explicit empty domain must retain the AWS-managed endpoint fallback."
  }

  assert {
    condition     = length(aws_route53_zone.public) == 0 && length(aws_acm_certificate.api) == 0 && length(aws_acm_certificate.frontend) == 0
    error_message = "The no-domain fallback must not create Route 53 or ACM resources."
  }

  assert {
    condition     = output.tenant_frontend_url == null && length(aws_route53_record.tenant_frontend_certificate_validation) == 0
    error_message = "The no-domain fallback must not expose or validate a company-specific frontend hostname."
  }

  assert {
    condition = (
      length(aws_sesv2_email_identity.invitation) == 0 &&
      length(aws_sesv2_email_identity_mail_from_attributes.invitation) == 0 &&
      length(aws_route53_record.invitation_dkim) == 0 &&
      length(aws_route53_record.invitation_mail_from_mx) == 0 &&
      length(aws_route53_record.invitation_mail_from_spf) == 0 &&
      length(aws_route53_record.invitation_dmarc) == 0 &&
      length(aws_iam_role_policy.ecs_ses_send) == 0 &&
      length([for entry in local.backend_environment : entry if startswith(entry.name, "INVITATION_")]) == 0 &&
      output.invitation_email_identity_arn == null &&
      output.invitation_from_address == null &&
      output.invitation_activation_url == null &&
      output.invitation_smtp_parameter_names == null &&
      length(aws_iam_role_policy.invitation_smtp_parameters) == 0 &&
      length(local.invitation_smtp_secrets) == 0
    )
    error_message = "The no-domain fallback must leave invitation email fail-closed without SES, DNS, IAM, or runtime configuration."
  }

  assert {
    condition = (
      toset(aws_apigatewayv2_api.backend.cors_configuration[0].allow_headers) == toset([
        "Authorization",
        "Content-Type",
        "Idempotency-Key",
        "If-Match",
        "X-Correlation-Id",
        "X-Tenant-Subdomain"
      ]) &&
      toset(aws_apigatewayv2_api.backend.cors_configuration[0].expose_headers) == toset(["X-Correlation-Id", "Content-Disposition"])
    )
    error_message = "API Gateway CORS must permit idempotent commands and expose the correlation header to browser clients."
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

run "pharm_note_domain_default" {
  command = plan

  assert {
    condition     = local.custom_domain_enabled && local.create_route53_zone && var.domain_name == "pharm-note.com"
    error_message = "The prototype default must activate pharm-note.com and create its Route 53 hosted zone."
  }

  assert {
    condition     = length(aws_route53_zone.public) == 1 && length(aws_acm_certificate.api) == 1 && length(aws_acm_certificate.frontend) == 1
    error_message = "Custom domains require one hosted zone and the two region-specific certificates."
  }

  assert {
    condition = (
      output.frontend_url == "https://pharm-note.com" &&
      output.tenant_frontend_url == "https://dapharm.pharm-note.com" &&
      output.backend_base_url == "https://api.pharm-note.com"
    )
    error_message = "The zone apex, Dapharm company hostname, and api subdomain must become the public application URLs."
  }

  assert {
    condition = (
      length(local.frontend_origins) == 3 &&
      local.frontend_origins[1] == "https://pharm-note.com" &&
      local.frontend_origins[2] == "https://dapharm.pharm-note.com"
    )
    error_message = "CORS must include the Dapharm company hostname while retaining the managed and apex origins."
  }

  assert {
    condition = (
      length(aws_acm_certificate.frontend[0].subject_alternative_names) == 1 &&
      length(aws_route53_record.tenant_frontend_certificate_validation) == 1
    )
    error_message = "The frontend certificate and DNS validation must include one company-specific hostname."
  }

  assert {
    condition = (
      length(aws_sesv2_email_identity.invitation) == 1 &&
      aws_sesv2_email_identity.invitation[0].email_identity == "pharm-note.com" &&
      aws_sesv2_email_identity.invitation[0].dkim_signing_attributes[0].next_signing_key_length == "RSA_2048_BIT" &&
      length(aws_sesv2_email_identity_mail_from_attributes.invitation) == 1 &&
      aws_sesv2_email_identity_mail_from_attributes.invitation[0].mail_from_domain == "bounce.pharm-note.com" &&
      aws_sesv2_email_identity_mail_from_attributes.invitation[0].behavior_on_mx_failure == "REJECT_MESSAGE" &&
      length(aws_route53_record.invitation_dkim) == 3 &&
      toset(aws_route53_record.invitation_mail_from_mx[0].records) == toset(["10 feedback-smtp.ap-northeast-2.amazonses.com"]) &&
      toset(aws_route53_record.invitation_mail_from_spf[0].records) == toset(["v=spf1 include:amazonses.com ~all"]) &&
      toset(aws_route53_record.invitation_dmarc[0].records) == toset(["v=DMARC1; p=none; adkim=r; aspf=r"]) &&
      toset(local.invitation_ses_identity_arns) == toset([
        "arn:aws:ses:ap-northeast-2:123456789012:identity/pharm-note.com",
        "arn:aws:ses:ap-northeast-2:123456789012:identity/qa-recipient@example.com"
      ]) &&
      toset(local.invitation_ses_allowed_recipients) == toset([
        "qa-recipient@example.com",
        "*@simulator.amazonses.com"
      ]) &&
      length(aws_iam_role_policy.ecs_ses_send) == 1
    )
    error_message = "The default domain must create authenticated mail records and a sender-restricted task policy covering only the exact sandbox identities."
  }

  assert {
    condition = (
      one([for entry in local.backend_environment : entry.value if entry.name == "INVITATION_PROVIDER"]) == "ses" &&
      one([for entry in local.backend_environment : entry.value if entry.name == "INVITATION_FROM_ADDRESS"]) == "invite@pharm-note.com" &&
      length([for entry in local.backend_environment : entry if entry.name == "INVITATION_FROM_IDENTITY_ARN"]) == 0 &&
      one([for entry in local.backend_environment : entry.value if entry.name == "INVITATION_ACTIVATION_URL_TEMPLATE"]) == "https://dapharm.pharm-note.com/activate" &&
      output.invitation_from_address == "invite@pharm-note.com" &&
      output.invitation_activation_url == "https://dapharm.pharm-note.com/activate" &&
      length(aws_iam_role_policy.invitation_smtp_parameters) == 0 &&
      length(local.invitation_smtp_secrets) == 0 &&
      length([for entry in local.backend_environment : entry if startswith(entry.name, "INVITATION_SMTP_")]) == 0
    )
    error_message = "The ECS task must receive the verified sender and exact Dapharm activation route without a same-account delegation ARN."
  }
}

run "custom_domain_without_tenant_hostname" {
  command = plan

  variables {
    tenant_frontend_subdomain = ""
  }

  assert {
    condition = (
      output.tenant_frontend_url == null &&
      length(local.frontend_origins) == 2 &&
      local.frontend_origins[1] == "https://pharm-note.com" &&
      length(aws_acm_certificate.frontend[0].subject_alternative_names) == 0 &&
      length(aws_route53_record.tenant_frontend_certificate_validation) == 0 &&
      length(aws_amplify_domain_association.web[0].sub_domain) == 1
    )
    error_message = "An empty tenant frontend label must preserve the apex-only custom-domain configuration."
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

run "uat_bootstrap_is_stopped_and_reuses_existing_platform" {
  command = plan
  variables {
    uat_enabled            = true
    uat_clone_id           = "test-generation-01"
    uat_retained_clone_ids = ["test-generation-00"]
    route53_zone_id        = "Z1234567890"
  }
  assert {
    condition     = aws_ecs_service.uat[0].desired_count == 0 && !aws_ecs_service.uat[0].enable_execute_command && !var.main_runtime_enforced
    error_message = "Bootstrap must provision UAT without starting compute or prematurely enforcing main credentials."
  }
  assert {
    condition     = length(aws_route53_zone.public) == 0 && aws_db_instance.postgres.db_name == "pharmnote" && aws_db_instance.postgres.port == 5432 && aws_db_instance.postgres.instance_class == "db.t4g.micro"
    error_message = "UAT must preserve the existing database host capacity, listener and hosted zone."
  }
  assert {
    condition     = aws_amplify_branch.uat[0].branch_name == "uat" && !aws_amplify_branch.uat[0].enable_auto_build && aws_ecs_task_definition.uat[0].cpu == "512" && aws_ecs_task_definition.uat[0].memory == "1024"
    error_message = "UAT requires explicit web publishing and bounded application compute."
  }
  assert {
    condition     = toset(keys(aws_efs_access_point.uat)) == toset(["test-generation-00", "test-generation-01"]) && aws_efs_access_point.uat["test-generation-01"].root_directory[0].path == "/uat/test-generation-01" && aws_efs_access_point.uat["test-generation-01"].posix_user[0].uid == 10002
    error_message = "Current and retained file generations must be separate, explicit namespaces."
  }
  assert {
    condition     = aws_ecr_repository.uat_operator[0].image_tag_mutability == "IMMUTABLE" && jsondecode(aws_ecr_lifecycle_policy.uat_operator[0].policy).rules[0].selection.countNumber == 5
    error_message = "Operator images must have independent bounded retention and immutable tags."
  }
  assert {
    condition     = length(aws_acm_certificate.frontend[0].subject_alternative_names) == 2 && contains(aws_acm_certificate.frontend[0].subject_alternative_names, "uat.pharm-note.com") && contains(aws_acm_certificate.frontend[0].subject_alternative_names, "dapharm.pharm-note.com")
    error_message = "UAT certificate expansion must retain the existing company hostname."
  }
}

run "uat_runtime_and_maintenance_permissions" {
  command = plan
  override_resource {
    target          = aws_ecs_service.backend
    override_during = plan
    values          = { arn = "arn:aws:ecs:ap-northeast-2:123456789012:service/pharmnote-prototype/backend" }
  }
  override_resource {
    target          = aws_ecs_service.uat[0]
    override_during = plan
    values          = { arn = "arn:aws:ecs:ap-northeast-2:123456789012:service/pharmnote-prototype/backend-uat" }
  }
  variables {
    uat_enabled           = true
    uat_clone_id          = "test-generation-01"
    main_runtime_enforced = true
  }
  assert {
    condition = alltrue([for name, value in {
      AUTH_PROTOTYPE_ADMIN_SHORTCUT_ENABLED  = "true"
      AUTH_PROTOTYPE_ADMIN_SHORTCUT_TENANT   = "demo"
      AUTH_PROTOTYPE_ADMIN_SHORTCUT_LOGIN_ID = "admin"
      AUTH_JWT_ISSUER                        = "pharmnote-uat"
    } : one([for item in jsondecode(aws_ecs_task_definition.uat[0].container_definitions)[0].environment : item.value if item.name == name]) == value])
    error_message = "UAT shortcut must target only the fixed demo administrator and retain the UAT issuer and external tester allowlist."
  }
  assert {
    condition     = alltrue([for secret in jsondecode(aws_ecs_task_definition.uat[0].container_definitions)[0].secrets : startswith(secret.valueFrom, "${local.parameter_arn_prefix}/pharmnote-prototype/uat/generations/test-generation-01/")]) && length(jsondecode(aws_ecs_task_definition.uat[0].container_definitions)[0].secrets) == 6
    error_message = "UAT application secrets must come only from the active generation."
  }
  assert {
    condition     = one([for item in jsondecode(aws_ecs_task_definition.uat[0].container_definitions)[0].environment : item.value if item.name == "SPRING_DATASOURCE_HIKARI_MAXIMUMPOOLSIZE"]) == "2" && one([for item in jsondecode(aws_ecs_task_definition.uat[0].container_definitions)[0].environment : item.value if item.name == "INVITATION_PROVIDER"]) == "unconfigured"
    error_message = "UAT must limit its database pool and disable real invitation delivery."
  }
  assert {
    condition = alltrue([for key, value in {
      SPRING_DATASOURCE_HIKARI_MINIMUMIDLE       = "0"
      SPRING_DATASOURCE_HIKARI_CONNECTIONTIMEOUT = "5000"
      SPRING_DATASOURCE_HIKARI_CONNECTIONINITSQL = "SET statement_timeout = '15s'; SET lock_timeout = '2s'; SET idle_in_transaction_session_timeout = '30s'"
    } : one([for item in jsondecode(aws_ecs_task_definition.uat[0].container_definitions)[0].environment : item.value if item.name == key]) == value])
    error_message = "Use Spring Boot environment binding names without word-separating underscores inside Hikari property names."
  }
  assert {
    condition     = one([for item in local.backend_environment : item.value if item.name == "SPRING_LIQUIBASE_ENABLED"]) == "false" && length([for item in jsondecode(aws_ecs_task_definition.backend.container_definitions)[0].secrets : item if startswith(item.name, "DB_MIGRATION_")]) == 0
    error_message = "Enforced main must not receive owner migration credentials or run in-process Liquibase."
  }
  assert {
    condition     = jsondecode(aws_iam_role_policy.uat_stop[0].policy).Statement[0].Resource == aws_ecs_service.uat[0].arn && jsondecode(aws_iam_role_policy.uat_main_recovery[0].policy).Statement[0].Resource == aws_ecs_service.backend.arn
    error_message = "UAT stop and main recovery must have separate exact service scopes."
  }
  assert {
    condition     = !strcontains(aws_iam_role_policy.uat_backend_deploy[0].policy, "ecs:") && !strcontains(aws_iam_role_policy.uat_backend_deploy[0].policy, "iam:PassRole") && !strcontains(aws_iam_role_policy.uat_files[0].policy, "secretsmanager:") && !strcontains(aws_iam_role_policy.uat_files[0].policy, "ses:")
    error_message = "UAT image publishing and runtime files must not imply deployment, production secrets or email rights."
  }
  assert {
    condition     = contains([for statement in jsondecode(aws_efs_file_system_policy.uat_isolation[0].policy).Statement : try(statement.Sid, "")], "OperatorCannotWriteMain") && contains([for statement in jsondecode(aws_efs_file_system_policy.uat_isolation[0].policy).Statement : try(statement.Sid, "")], "DenyAnonymousAndUnknownClients")
    error_message = "EFS must explicitly deny anonymous access and operator writes outside the UAT generation."
  }
}

run "smtp_starttls_exact_secrets_and_uat_isolation" {
  command = plan
  override_resource {
    target          = aws_ecs_service.backend
    override_during = plan
    values          = { id = "arn:aws:ecs:ap-northeast-2:123456789012:service/pharmnote-prototype/backend" }
  }
  override_resource {
    target          = aws_ecs_service.uat[0]
    override_during = plan
    values          = { id = "arn:aws:ecs:ap-northeast-2:123456789012:service/pharmnote-prototype/backend-uat" }
  }
  override_data {
    target = data.aws_kms_alias.uat_evidence[0]
    values = { target_key_arn = "arn:aws:kms:ap-northeast-2:123456789012:key/mock-evidence-key" }
  }
  variables {
    invitation_provider     = "smtp"
    invitation_from_address = "PharmNoteHelp@gmail.com"
    invitation_smtp_host    = "smtp.gmail.com"
    uat_enabled             = true
    uat_clone_id            = "smtp-isolation-01"
  }
  assert {
    condition = alltrue([for name, value in {
      INVITATION_PROVIDER                = "smtp"
      INVITATION_FROM_ADDRESS            = "PharmNoteHelp@gmail.com"
      INVITATION_ACTIVATION_URL_TEMPLATE = "https://dapharm.pharm-note.com/activate"
      INVITATION_SMTP_HOST               = "smtp.gmail.com"
      INVITATION_SMTP_PORT               = "587"
      INVITATION_SMTP_TLS_MODE           = "starttls"
    } : one([for entry in jsondecode(aws_ecs_task_definition.backend.container_definitions)[0].environment : entry.value if entry.name == name]) == value])
    error_message = "The main task must receive the reviewed SMTP sender, activation URL and STARTTLS configuration."
  }
  assert {
    condition = (
      length(jsondecode(aws_ecs_task_definition.backend.container_definitions)[0].secrets) == 6 &&
      alltrue([for name, path in local.invitation_smtp_parameter_names :
        one([for entry in jsondecode(aws_ecs_task_definition.backend.container_definitions)[0].secrets : entry.valueFrom if entry.name == name]) == "${local.parameter_arn_prefix}${path}"
      ]) &&
      alltrue([for entry in local.backend_environment : !contains(["INVITATION_SMTP_USERNAME", "INVITATION_SMTP_PASSWORD"], entry.name)]) &&
      toset(values(output.invitation_smtp_parameter_names)) == toset([
        "/pharmnote-prototype/main/invitation-smtp/SMTP_USERNAME",
        "/pharmnote-prototype/main/invitation-smtp/SMTP_PASSWORD"
      ])
    )
    error_message = "SMTP credentials must exist only as the two exact ECS secret references, never plaintext environment values."
  }
  assert {
    condition = (
      aws_iam_role_policy.invitation_smtp_parameters[0].role == aws_iam_role.ecs_execution.id &&
      length(jsondecode(aws_iam_role_policy.invitation_smtp_parameters[0].policy).Statement) == 1 &&
      toset(jsondecode(aws_iam_role_policy.invitation_smtp_parameters[0].policy).Statement[0].Action) == toset(["ssm:GetParameters"]) &&
      toset(jsondecode(aws_iam_role_policy.invitation_smtp_parameters[0].policy).Statement[0].Resource) == toset([
        "arn:aws:ssm:ap-northeast-2:123456789012:parameter/pharmnote-prototype/main/invitation-smtp/SMTP_USERNAME",
        "arn:aws:ssm:ap-northeast-2:123456789012:parameter/pharmnote-prototype/main/invitation-smtp/SMTP_PASSWORD"
      ])
    )
    error_message = "Only the main execution role may read the exact two SMTP parameters without wildcards or write/decrypt administration."
  }
  assert {
    condition = (
      length(aws_iam_role_policy.ecs_ses_send) == 1 &&
      local.invitation_ses_from_address == "invite@pharm-note.com" &&
      length(aws_sesv2_email_identity.invitation) == 1 &&
      length(aws_route53_record.invitation_dkim) == 3 &&
      length(aws_route53_record.invitation_mail_from_mx) == 1 &&
      length([for rule in aws_security_group.backend.egress : rule if rule.from_port == 587 && rule.to_port == 587 && rule.protocol == "tcp"]) == 1 &&
      length([for rule in aws_security_group.backend.egress : rule if rule.from_port == 465 || rule.from_port == 25]) == 0
    )
    error_message = "SMTP preparation must retain the old task's exact SES grant and rollback resources while opening only the selected submission port."
  }
  assert {
    condition = (
      one([for entry in jsondecode(aws_ecs_task_definition.uat[0].container_definitions)[0].environment : entry.value if entry.name == "INVITATION_PROVIDER"]) == "unconfigured" &&
      length([for entry in jsondecode(aws_ecs_task_definition.uat[0].container_definitions)[0].environment : entry if startswith(entry.name, "INVITATION_SMTP_")]) == 0 &&
      alltrue([for entry in jsondecode(aws_ecs_task_definition.uat[0].container_definitions)[0].secrets : !startswith(entry.name, "INVITATION_")]) &&
      alltrue([for resource in jsondecode(aws_iam_role_policy.uat_parameters[0].policy).Statement[0].Resource : !strcontains(resource, "/main/")]) &&
      length([for rule in aws_security_group.uat[0].egress : rule if contains([25, 465, 587], rule.from_port)]) == 0
    )
    error_message = "UAT must keep invitation delivery disabled without SMTP secrets, main-secret access or SMTP egress."
  }
  assert {
    condition = alltrue(flatten([
      for statement in jsondecode(aws_iam_role_policy.uat_operator[0].policy).Statement : [
        for resource in try(tolist(statement.Resource), [statement.Resource]) :
        alltrue([for secret in local.invitation_smtp_secrets : !startswith(secret.valueFrom, trimsuffix(resource, "*"))])
      ] if try(contains(statement.Action, "ssm:GetParameter"), false)
    ]))
    error_message = "The UAT maintenance operator must not inherit SMTP credentials through its existing parameter prefixes."
  }
}

run "smtp_implicit_tls_default_port" {
  command = plan
  variables {
    invitation_provider      = "smtp"
    invitation_from_address  = "invitations@example.com"
    invitation_smtp_host     = "smtp.example.com"
    invitation_smtp_tls_mode = "implicit"
  }
  assert {
    condition = (
      one([for entry in local.backend_environment : entry.value if entry.name == "INVITATION_SMTP_PORT"]) == "465" &&
      one([for entry in local.backend_environment : entry.value if entry.name == "INVITATION_SMTP_TLS_MODE"]) == "implicit" &&
      length([for rule in aws_security_group.backend.egress : rule if rule.from_port == 465 && rule.to_port == 465]) == 1 &&
      length([for rule in aws_security_group.backend.egress : rule if rule.from_port == 587]) == 0
    )
    error_message = "Implicit TLS must use only port465 when the port is omitted."
  }
}

run "smtp_explicit_starttls_port" {
  command = plan
  variables {
    invitation_provider     = "smtp"
    invitation_from_address = "invitations@example.com"
    invitation_smtp_host    = "smtp.example.com"
    invitation_smtp_port    = 587
  }
  assert {
    condition     = local.invitation_smtp_port == 587
    error_message = "Explicit STARTTLS port587 must remain valid."
  }
}

run "ses_can_retain_staged_smtp_configuration_without_access" {
  command = plan
  variables {
    invitation_from_address = "invitations@example.com"
    invitation_smtp_host    = "smtp.example.com"
  }
  assert {
    condition = (
      one([for entry in local.backend_environment : entry.value if entry.name == "INVITATION_PROVIDER"]) == "ses" &&
      output.invitation_from_address == "invite@pharm-note.com" &&
      length(local.invitation_smtp_secrets) == 0 &&
      length(aws_iam_role_policy.invitation_smtp_parameters) == 0 &&
      length([for entry in local.backend_environment : entry if startswith(entry.name, "INVITATION_SMTP_")]) == 0 &&
      length([for rule in aws_security_group.backend.egress : rule if contains([25, 465, 587], rule.from_port)]) == 0
    )
    error_message = "Staging host/sender values must not change SES or authorize SMTP until explicit provider selection."
  }
}

run "smtp_rejects_missing_sender" {
  command = plan
  variables {
    invitation_provider  = "smtp"
    invitation_smtp_host = "smtp.example.com"
  }
  expect_failures = [var.invitation_from_address]
}

run "smtp_rejects_missing_host" {
  command = plan
  variables {
    invitation_provider     = "smtp"
    invitation_from_address = "invitations@example.com"
  }
  expect_failures = [var.invitation_smtp_host]
}

run "smtp_rejects_no_domain" {
  command = plan
  variables {
    domain_name             = ""
    invitation_provider     = "smtp"
    invitation_from_address = "invitations@example.com"
    invitation_smtp_host    = "smtp.example.com"
  }
  expect_failures = [var.invitation_provider]
}

run "smtp_rejects_plaintext" {
  command = plan
  variables {
    invitation_smtp_tls_mode = "none"
  }
  expect_failures = [var.invitation_smtp_tls_mode]
}

run "smtp_rejects_wrong_port_for_starttls" {
  command = plan
  variables {
    invitation_smtp_port = 465
  }
  expect_failures = [var.invitation_smtp_port]
}

run "smtp_rejects_wrong_port_for_implicit" {
  command = plan
  variables {
    invitation_smtp_tls_mode = "implicit"
    invitation_smtp_port     = 587
  }
  expect_failures = [var.invitation_smtp_port]
}

run "smtp_rejects_credential_url_as_host" {
  command = plan
  variables {
    invitation_smtp_host = "smtp://user:password@example.com:587"
  }
  expect_failures = [var.invitation_smtp_host]
}

run "smtp_rejects_sender_header_injection" {
  command = plan
  variables {
    invitation_from_address = "invitations@example.com\nBcc: someone@example.com"
  }
  expect_failures = [var.invitation_from_address]
}

run "invitation_rejects_unknown_provider" {
  command = plan
  variables {
    invitation_provider = "unknown"
  }
  expect_failures = [var.invitation_provider]
}

run "smtp_can_retire_ses_permission_after_cutover" {
  command = plan
  variables {
    invitation_provider         = "smtp"
    invitation_from_address     = "invitations@example.com"
    invitation_smtp_host        = "smtp.example.com"
    invitation_ses_send_enabled = false
  }
  assert {
    condition     = length(aws_iam_role_policy.ecs_ses_send) == 0 && length(aws_sesv2_email_identity.invitation) == 1 && length(aws_route53_record.invitation_dkim) == 3 && length(aws_iam_role_policy.invitation_smtp_parameters) == 1
    error_message = "Explicit retirement must remove only the old main send grant while retaining mail identities and SMTP access."
  }
}

run "cannot_retire_ses_permission_while_selected" {
  command = plan
  variables {
    invitation_ses_send_enabled = false
  }
  expect_failures = [var.invitation_ses_send_enabled]
}

run "shared_uat_uses_approved_memory_and_preserves_application_boundaries" {
  command = plan
  override_resource {
    target          = aws_service_discovery_service.backend
    override_during = plan
    values          = { arn = "arn:aws:servicediscovery:ap-northeast-2:123456789012:service/srv-main" }
  }
  override_resource {
    target          = aws_service_discovery_service.uat[0]
    override_during = plan
    values          = { arn = "arn:aws:servicediscovery:ap-northeast-2:123456789012:service/srv-uat" }
  }
  override_resource {
    target          = aws_ecs_task_definition.uat[0]
    override_during = plan
    values          = { arn = "arn:aws:ecs:ap-northeast-2:123456789012:task-definition/pharmnote-prototype-uat-backend:1" }
  }
  override_data {
    target = data.aws_kms_alias.uat_evidence[0]
    values = { target_key_arn = "arn:aws:kms:ap-northeast-2:123456789012:key/mock" }
  }
  variables {
    uat_enabled                = true
    main_runtime_enforced      = true
    uat_clone_id               = "shared-test-01"
    uat_shared_task_enabled    = true
    uat_shared_routing_enabled = true
    uat_shared_image_digest    = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  }
  assert {
    condition     = aws_ecs_task_definition.backend.cpu == "512" && aws_ecs_task_definition.backend.memory == "2048" && aws_ecs_service.uat[0].desired_count == 0 && aws_ecs_service.backend.deployment_minimum_healthy_percent == 0 && aws_ecs_service.backend.deployment_maximum_percent == 100 && aws_ecs_service.backend.availability_zone_rebalancing == "DISABLED"
    error_message = "Shared UAT must use approved 0.5 vCPU/2 GiB without adding task count or deployment overlap."
  }
  assert {
    condition     = length(jsondecode(aws_ecs_task_definition.backend.container_definitions)) == 5 && sum([for c in jsondecode(aws_ecs_task_definition.backend.container_definitions) : try(c.memory, c.memoryReservation)]) <= 2048 && one([for c in jsondecode(aws_ecs_task_definition.backend.container_definitions) : c.memoryReservation == 16 && !can(c.memory) if c.name == "rds-tunnel"]) && one([for c in jsondecode(aws_ecs_task_definition.backend.container_definitions) : c.dependsOn[0].containerName == "gateway-init" && c.dependsOn[0].condition == "SUCCESS" if c.name == "gateway"])
    error_message = "Both JVMs, gateway and tunnel must fit inside the approved allocation."
  }
  assert {
    condition     = one([for c in jsondecode(aws_ecs_task_definition.backend.container_definitions) : c.memory == 960 && contains(c.entryPoint, "-Xmx224m") if c.name == "backend"]) && one([for c in jsondecode(aws_ecs_task_definition.backend.container_definitions) : c.memory == 896 && contains(c.entryPoint, "-Xmx128m") if c.name == "uat-backend"])
    error_message = "Increase both container limits while retaining heap caps to preserve native-memory headroom."
  }
  assert {
    condition     = alltrue([for c in jsondecode(aws_ecs_task_definition.backend.container_definitions) : c.readonlyRootFilesystem if c.name != "rds-tunnel"]) && one([for c in jsondecode(aws_ecs_task_definition.backend.container_definitions) : c.essential if c.name == "uat-backend"])
    error_message = "Read-only application roots and UAT-driven task recovery must remain enabled."
  }
  assert {
    condition     = alltrue([for c in jsondecode(aws_ecs_task_definition.backend.container_definitions) : c.healthCheck.startPeriod == 300 && c.healthCheck.retries == 6 if contains(["backend", "uat-backend"], c.name)])
    error_message = "Shared JVMs need the measured cold-start grace within the existing half-vCPU task."
  }
  assert {
    condition     = alltrue([for c in jsondecode(aws_ecs_task_definition.backend.container_definitions) : alltrue([for secret in c.secrets : startswith(secret.valueFrom, "${local.parameter_arn_prefix}/pharmnote-prototype/uat/generations/shared-test-01/")]) && c.mountPoints[0].sourceVolume == "uat-private-data" if c.name == "uat-backend"])
    error_message = "The UAT container must receive only its generation secrets and own file mount."
  }
  assert {
    condition     = aws_apigatewayv2_integration.backend.request_parameters["overwrite:header.X-Pharmnote-Runtime"] == "main" && aws_apigatewayv2_integration.uat[0].request_parameters["overwrite:header.X-Pharmnote-Runtime"] == "uat" && aws_apigatewayv2_integration.uat[0].integration_uri == aws_apigatewayv2_integration.backend.integration_uri
    error_message = "Each API must overwrite the selector before reaching the shared ECS-managed registry."
  }
  assert {
    condition     = one([for c in jsondecode(aws_ecs_task_definition.uat_operator[0].container_definitions) : one([for e in c.environment : e.value if e.name == "UAT_SHARED_TASK_ENABLED"])]) == "true"
    error_message = "Legacy lifecycle operations must fail closed when UAT shares the main task."
  }
}

run "shared_routing_requires_shared_task" {
  command = plan
  variables {
    uat_enabled                = true
    uat_clone_id               = "shared-test-01"
    uat_shared_routing_enabled = true
  }
  expect_failures = [aws_apigatewayv2_integration.uat]
}

run "retired_uat_has_no_route_or_sidecar_and_preserves_stored_generations" {
  command = plan
  override_resource {
    target          = aws_ecs_task_definition.uat[0]
    override_during = plan
    values          = { arn = "arn:aws:ecs:ap-northeast-2:123456789012:task-definition/pharmnote-prototype-uat-backend:1" }
  }
  variables {
    uat_enabled           = true
    uat_retired           = true
    main_runtime_enforced = true
    uat_clone_id          = "retired-test-01"
  }
  assert {
    condition     = aws_ecs_task_definition.backend.cpu == "512" && aws_ecs_task_definition.backend.memory == "2048" && toset([for c in jsondecode(aws_ecs_task_definition.backend.container_definitions) : c.name]) == toset(["backend", "rds-tunnel"])
    error_message = "Retirement must leave exactly main and the operator tunnel in the 2 GiB task."
  }
  assert {
    condition     = length(aws_apigatewayv2_route.uat) == 0 && length(aws_apigatewayv2_stage.uat) == 0 && length(aws_apigatewayv2_api_mapping.uat) == 0 && aws_ecs_service.uat[0].desired_count == 0 && length(aws_efs_access_point.uat) == 1 && length(aws_iam_role_policy.shared_uat_parameters) == 0
    error_message = "Remove UAT traffic and shared credential grants; preserve stopped service and stored data."
  }
  assert {
    condition     = one([for c in jsondecode(aws_ecs_task_definition.backend.container_definitions) : c.memory == 1792 && contains(c.entryPoint, "-Xmx224m") if c.name == "backend"]) && one([for c in jsondecode(aws_ecs_task_definition.uat_operator[0].container_definitions) : one([for e in c.environment : e.value if e.name == "UAT_RETIRED"])]) == "true"
    error_message = "Main keeps its approved limit and the operator must enforce permanent retirement."
  }
  assert {
    condition     = aws_ecs_service.backend.deployment_minimum_healthy_percent == 0 && aws_ecs_service.backend.deployment_maximum_percent == 100 && aws_ecs_service.backend.availability_zone_rebalancing == "DISABLED"
    error_message = "Retirement must preserve one-task deployments."
  }
}

run "retirement_rejects_shared_runtime" {
  command = plan
  variables {
    uat_enabled             = true
    uat_retired             = true
    main_runtime_enforced   = true
    uat_clone_id            = "retired-test-01"
    uat_shared_task_enabled = true
    uat_shared_image_digest = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  }
  expect_failures = [aws_ecs_task_definition.backend]
}
