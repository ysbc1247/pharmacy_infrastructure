variable "uat_enabled" {
  description = "Provision isolated, normally stopped UAT resources on the existing host infrastructure."
  type        = bool
  default     = false
}

variable "uat_retired" {
  description = "Permanently disable UAT runtime operations and public API routing while retaining stored generations."
  type        = bool
  default     = false
}

variable "uat_clone_id" {
  description = "Verified clone generation; selects private files and parameter names, never secret values."
  type        = string
  default     = "unprovisioned"
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9_-]{7,63}$", var.uat_clone_id))
    error_message = "Use an explicit safe clone generation identifier."
  }
}

variable "uat_retained_clone_ids" {
  description = "Previous UAT file generations retained for coordinated rollback; removal is an operator decision."
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for id in var.uat_retained_clone_ids : can(regex("^[a-z0-9][a-z0-9_-]{7,63}$", id))])
    error_message = "Retained clone identifiers must use the same safe generation format."
  }
}

variable "main_runtime_enforced" {
  description = "Enable only after the dedicated main runtime role and Standard SSM credentials are provisioned."
  type        = bool
  default     = false
}

locals {
  uat_name                = "${local.name}-uat"
  uat_frontend_domain     = "uat.${var.domain_name}"
  uat_api_domain          = "uat-api.${var.domain_name}"
  uat_parameter_prefix    = "/${local.name}/uat/generations/${var.uat_clone_id}"
  parameter_arn_prefix    = "arn:${data.aws_partition.current.partition}:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter"
  main_runtime_parameters = "${local.parameter_arn_prefix}/${local.name}/main/runtime"
  uat_origins             = var.uat_enabled ? ["https://${local.uat_frontend_domain}", "https://uat.${aws_amplify_app.web.default_domain}"] : []
  uat_secret_names        = ["DB_USERNAME", "DB_PASSWORD", "AUTH_JWT_SECRET", "SIGNATURE_STORAGE_ENCRYPTION_KEY_BASE64", "UAT_AUTH_NOT_BEFORE", "UAT_ALLOWED_USER_IDS"]
}

resource "aws_security_group" "uat" {
  count       = var.uat_enabled ? 1 : 0
  name        = local.uat_name
  description = "UAT backend reachable only through the shared API Gateway VPC Link"
  vpc_id      = aws_vpc.main.id
  ingress {
    description     = "UAT HTTP from the existing VPC Link"
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.api_gateway_vpc_link.id]
  }
  egress {
    description = "AWS APIs and image delivery over TLS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  dynamic "egress" {
    for_each = toset([5432, 2049, 53])
    content {
      description = "Database file storage and DNS inside the existing VPC"
      from_port   = egress.value
      to_port     = egress.value
      protocol    = "tcp"
      cidr_blocks = [var.vpc_cidr]
    }
  }
  egress {
    description = "VPC DNS over UDP"
    from_port   = 53
    to_port     = 53
    protocol    = "udp"
    cidr_blocks = [var.vpc_cidr]
  }
}

resource "aws_efs_access_point" "uat" {
  for_each       = var.uat_enabled ? setunion(var.uat_retained_clone_ids, toset([var.uat_clone_id])) : toset([])
  file_system_id = aws_efs_file_system.private_data.id
  posix_user {
    gid = 10002
    uid = 10002
  }
  root_directory {
    path = "/uat/${each.key}"
    creation_info {
      owner_gid   = 10002
      owner_uid   = 10002
      permissions = "0700"
    }
  }
  tags = { Name = "${local.uat_name}-${each.key}", CloneId = each.key, Environment = "uat" }
}

resource "aws_cloudwatch_log_group" "uat" {
  count             = var.uat_enabled ? 1 : 0
  name              = "/ecs/${local.uat_name}"
  retention_in_days = 7
}

resource "aws_iam_role" "uat_execution" {
  count              = var.uat_enabled ? 1 : 0
  name               = "${local.uat_name}-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_trust.json
}

resource "aws_iam_role_policy_attachment" "uat_execution" {
  count      = var.uat_enabled ? 1 : 0
  role       = aws_iam_role.uat_execution[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "uat_parameters" {
  count = var.uat_enabled ? 1 : 0
  name  = "read-current-uat-generation"
  role  = aws_iam_role.uat_execution[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow", Action = ["ssm:GetParameters"],
      Resource = [for name in local.uat_secret_names : "${local.parameter_arn_prefix}${local.uat_parameter_prefix}/${name}"]
    }]
  })
}

resource "aws_iam_role" "uat_task" {
  count              = var.uat_enabled ? 1 : 0
  name               = "${local.uat_name}-task"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_trust.json
}

resource "aws_iam_role_policy" "uat_files" {
  count = var.uat_enabled ? 1 : 0
  name  = "current-uat-files-only"
  role  = aws_iam_role.uat_task[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow", Action = ["elasticfilesystem:ClientMount", "elasticfilesystem:ClientWrite"],
      Resource  = aws_efs_file_system.private_data.arn,
      Condition = { StringEquals = { "elasticfilesystem:AccessPointArn" = aws_efs_access_point.uat[var.uat_clone_id].arn } }
    }]
  })
}

resource "aws_ecs_task_definition" "uat" {
  count                    = var.uat_enabled ? 1 : 0
  family                   = "${local.uat_name}-backend"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 512
  memory                   = 1024
  execution_role_arn       = aws_iam_role.uat_execution[0].arn
  task_role_arn            = aws_iam_role.uat_task[0].arn
  volume {
    name = "private-data"
    efs_volume_configuration {
      file_system_id     = aws_efs_file_system.private_data.id
      transit_encryption = "ENABLED"
      authorization_config {
        access_point_id = aws_efs_access_point.uat[var.uat_clone_id].id
        iam             = "ENABLED"
      }
    }
  }
  volume {
    name = "tmp"
  }
  container_definitions = jsonencode([{
    name         = "backend", image = "${aws_ecr_repository.backend.repository_url}:bootstrap", essential = true,
    portMappings = [{ name = "http", containerPort = 8080, hostPort = 8080, protocol = "tcp", appProtocol = "http" }],
    environment = [
      { name = "SPRING_PROFILES_ACTIVE", value = "prod" },
      { name = "APP_ENVIRONMENT", value = "uat" },
      { name = "DB_RUNTIME_ENFORCE", value = "true" },
      { name = "DB_EXPECTED_NAME", value = "pharmnote_uat" },
      { name = "DB_EXPECTED_USERNAME", value = "pharmnote_uat_runtime" },
      { name = "DB_URL", value = "jdbc:postgresql://${aws_db_instance.postgres.address}:5432/pharmnote_uat?sslmode=require" },
      { name = "SPRING_LIQUIBASE_ENABLED", value = "false" },
      { name = "SPRING_DATASOURCE_HIKARI_MAXIMUMPOOLSIZE", value = "2" },
      { name = "SPRING_DATASOURCE_HIKARI_MINIMUMIDLE", value = "0" },
      { name = "SPRING_DATASOURCE_HIKARI_CONNECTIONTIMEOUT", value = "5000" },
      { name = "SPRING_DATASOURCE_HIKARI_CONNECTIONINITSQL", value = "SET statement_timeout = '15s'; SET lock_timeout = '2s'; SET idle_in_transaction_session_timeout = '30s'" },
      { name = "UAT_CLONE_ID", value = var.uat_clone_id },
      { name = "AUTH_JWT_ISSUER", value = "pharmnote-uat" },
      { name = "AUTH_PROTOTYPE_ADMIN_SHORTCUT_ENABLED", value = "true" },
      { name = "AUTH_PROTOTYPE_ADMIN_SHORTCUT_TENANT", value = "demo" },
      { name = "AUTH_PROTOTYPE_ADMIN_SHORTCUT_LOGIN_ID", value = "admin" },
      { name = "INVITATION_PROVIDER", value = "unconfigured" },
      { name = "TENANT_BASE_DOMAIN", value = "pharmnote.local" },
      { name = "TENANT_LOCAL_HEADER_ENABLED", value = "true" },
      { name = "CORS_ALLOWED_ORIGINS", value = join(",", local.uat_origins) },
      { name = "SIGNATURE_STORAGE_ROOT", value = "/var/lib/pharmnote/private-data" }
    ],
    secrets = [for name in local.uat_secret_names : { name = name, valueFrom = "${local.parameter_arn_prefix}${local.uat_parameter_prefix}/${name}" }],
    mountPoints = [
      { sourceVolume = "private-data", containerPath = "/var/lib/pharmnote/private-data", readOnly = false },
      { sourceVolume = "tmp", containerPath = "/tmp", readOnly = false }
    ],
    readonlyRootFilesystem = true,
    linuxParameters        = { initProcessEnabled = true },
    logConfiguration = {
      logDriver = "awslogs",
      options   = { awslogs-group = aws_cloudwatch_log_group.uat[0].name, awslogs-region = var.aws_region, awslogs-stream-prefix = "backend" }
    },
    healthCheck = {
      command  = ["CMD-SHELL", "wget -q -O - http://localhost:8080/actuator/health/readiness >/dev/null || exit 1"],
      interval = 30, timeout = 5, retries = 3, startPeriod = 90
    }
  }])
  lifecycle {
    precondition {
      condition     = local.custom_domain_enabled
      error_message = "UAT requires the existing domain. Its operator separately verifies the deployed main runtime boundary before start."
    }
  }
}

resource "aws_service_discovery_service" "uat" {
  count = var.uat_enabled ? 1 : 0
  name  = "backend-uat"
  dns_config {
    namespace_id   = aws_service_discovery_private_dns_namespace.main.id
    routing_policy = "MULTIVALUE"
    dns_records {
      ttl  = 10
      type = "SRV"
    }
  }
}

resource "aws_ecs_service" "uat" {
  count                  = var.uat_enabled ? 1 : 0
  name                   = "backend-uat"
  cluster                = aws_ecs_cluster.main.id
  task_definition        = aws_ecs_task_definition.uat[0].arn
  desired_count          = 0
  launch_type            = "FARGATE"
  enable_execute_command = false
  wait_for_steady_state  = false
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  network_configuration {
    assign_public_ip = true
    security_groups  = [aws_security_group.uat[0].id]
    subnets          = values(aws_subnet.public)[*].id
  }
  service_registries {
    registry_arn   = aws_service_discovery_service.uat[0].arn
    container_name = "backend"
    container_port = 8080
  }
  lifecycle {
    ignore_changes = [desired_count, task_definition]
  }
  depends_on = [aws_efs_mount_target.private_data]
}

resource "aws_amplify_branch" "uat" {
  count             = var.uat_enabled ? 1 : 0
  app_id            = aws_amplify_app.web.id
  branch_name       = "uat"
  description       = "Manually released UAT build with isolated API configuration"
  stage             = "BETA"
  enable_auto_build = false
}

resource "aws_scheduler_schedule_group" "uat" {
  count = var.uat_enabled ? 1 : 0
  name  = local.uat_name
}

resource "aws_iam_role" "uat_stop" {
  count = var.uat_enabled ? 1 : 0
  name  = "${local.uat_name}-scheduled-stop"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow", Action = "sts:AssumeRole", Principal = { Service = "scheduler.amazonaws.com" },
      Condition = { StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id }, ArnEquals = { "aws:SourceArn" = aws_scheduler_schedule_group.uat[0].arn } }
    }]
  })
}

resource "aws_iam_role_policy" "uat_stop" {
  count = var.uat_enabled ? 1 : 0
  name  = "stop-uat-service-only"
  role  = aws_iam_role.uat_stop[0].id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "ecs:UpdateService", Resource = aws_ecs_service.uat[0].arn }]
  })
}

resource "aws_iam_role_policy" "main_runtime_parameters" {
  count = var.main_runtime_enforced ? 1 : 0
  name  = "main-runtime-credentials"
  role  = aws_iam_role.ecs_execution.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "ssm:GetParameters", Resource = ["${local.main_runtime_parameters}/DB_USERNAME", "${local.main_runtime_parameters}/DB_PASSWORD"] }]
  })
}

output "uat" {
  description = "Nonsecret release/operator configuration; null while UAT is disabled."
  value = var.uat_enabled ? {
    web_url          = "https://${local.uat_frontend_domain}", api_url = "https://${local.uat_api_domain}",
    cluster          = aws_ecs_cluster.main.name, service = aws_ecs_service.uat[0].name,
    task_definition  = aws_ecs_task_definition.uat[0].arn, execution_role = aws_iam_role.uat_execution[0].arn,
    task_role        = aws_iam_role.uat_task[0].arn, access_point = aws_efs_access_point.uat[var.uat_clone_id].id,
    parameter_prefix = local.uat_parameter_prefix, clone_id = var.uat_clone_id,
    schedule_group   = aws_scheduler_schedule_group.uat[0].name, stop_role = aws_iam_role.uat_stop[0].arn,
    amplify_app_id   = aws_amplify_app.web.id, amplify_branch = aws_amplify_branch.uat[0].branch_name,
    security_group   = aws_security_group.uat[0].id, subnets = values(aws_subnet.public)[*].id
  } : null
}
