locals {
  backend_readonly_root_filesystem    = true
  rds_tunnel_container_name           = "rds-tunnel"
  rds_tunnel_image                    = "public.ecr.aws/amazonlinux/amazonlinux@sha256:97daa826f6597bd39ab9dee373290b6ce8220f1686fce5e83b51294a45f7484d"
  rds_tunnel_readonly_root_filesystem = false

  backend_environment = concat(
    [
      { name = "SPRING_PROFILES_ACTIVE", value = "prod" },
      { name = "DB_URL", value = "jdbc:postgresql://${aws_db_instance.postgres.address}:5432/${var.database_name}" },
      { name = "DB_MIGRATION_CONTEXTS", value = "dev" },
      { name = "AUTH_JWT_ISSUER", value = "pharmnote-prototype" },
      { name = "AUTH_PROTOTYPE_ADMIN_SHORTCUT_ENABLED", value = "true" },
      { name = "TENANT_BASE_DOMAIN", value = "pharmnote.local" },
      { name = "TENANT_LOCAL_HEADER_ENABLED", value = "true" },
      { name = "CORS_ALLOWED_ORIGINS", value = join(",", local.frontend_origins) },
      { name = "SIGNATURE_STORAGE_ROOT", value = "/var/lib/pharmnote/private-data" }
    ],
    var.main_runtime_enforced ? [
      { name = "APP_ENVIRONMENT", value = "main" },
      { name = "DB_RUNTIME_ENFORCE", value = "true" },
      { name = "DB_EXPECTED_NAME", value = var.database_name },
      { name = "DB_EXPECTED_USERNAME", value = "pharmnote_main_runtime" },
      { name = "SPRING_LIQUIBASE_ENABLED", value = "false" }
    ] : [],
    local.custom_domain_enabled ? [
      { name = "AWS_REGION", value = var.aws_region },
      { name = "INVITATION_PROVIDER", value = var.invitation_provider },
      { name = "INVITATION_FROM_ADDRESS", value = local.invitation_from_address },
      { name = "INVITATION_ACTIVATION_URL_TEMPLATE", value = local.invitation_activation_url }
    ] : [],
    local.invitation_smtp_enabled ? [
      { name = "INVITATION_SMTP_HOST", value = var.invitation_smtp_host },
      { name = "INVITATION_SMTP_PORT", value = tostring(local.invitation_smtp_port) },
      { name = "INVITATION_SMTP_TLS_MODE", value = var.invitation_smtp_tls_mode }
    ] : []
  )
}

resource "aws_cloudwatch_log_group" "backend" {
  name              = "/ecs/${local.name}-backend"
  retention_in_days = 14
}

resource "aws_ecs_cluster" "main" {
  name = local.name
}

resource "aws_ecs_task_definition" "backend" {
  family                   = "${local.name}-backend"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 512
  memory                   = 2048
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

  depends_on = [aws_iam_role_policy.invitation_smtp_parameters]

  volume {
    name = "private-data"

    efs_volume_configuration {
      file_system_id     = aws_efs_file_system.private_data.id
      transit_encryption = "ENABLED"

      authorization_config {
        access_point_id = aws_efs_access_point.backend.id
        iam             = "ENABLED"
      }
    }
  }

  volume {
    name = "tmp"
  }

  dynamic "volume" {
    for_each = var.uat_shared_task_enabled ? [1] : []
    content {
      name = "uat-private-data"
      efs_volume_configuration {
        file_system_id     = aws_efs_file_system.private_data.id
        transit_encryption = "ENABLED"
        authorization_config {
          access_point_id = aws_efs_access_point.uat[var.uat_clone_id].id
          iam             = "ENABLED"
        }
      }
    }
  }
  dynamic "volume" {
    for_each = var.uat_shared_task_enabled ? toset(["uat-tmp", "gateway-tmp"]) : toset([])
    content { name = volume.value }
  }
  container_definitions = var.uat_shared_task_enabled ? jsonencode(local.shared_containers) : jsonencode(local.backend_containers)
  lifecycle {
    precondition {
      condition     = !var.uat_retired || (!var.uat_shared_task_enabled && !var.uat_shared_routing_enabled)
      error_message = "Retired UAT must have shared runtime and shared routing disabled."
    }
    precondition {
      condition     = !var.uat_shared_task_enabled || (var.uat_enabled && var.main_runtime_enforced && can(regex("^sha256:[0-9a-f]{64}$", var.uat_shared_image_digest)))
      error_message = "Shared UAT requires enabled isolation, restricted main credentials and an immutable UAT image digest."
    }
  }

}

resource "aws_ecs_service" "backend" {
  availability_zone_rebalancing = var.uat_shared_task_enabled || var.uat_retired ? "DISABLED" : "ENABLED"
  name                          = "backend"
  cluster                       = aws_ecs_cluster.main.id
  task_definition               = aws_ecs_task_definition.backend.arn
  desired_count                 = 0
  launch_type                   = "FARGATE"
  enable_execute_command        = true

  deployment_minimum_healthy_percent = var.uat_shared_task_enabled || var.uat_retired ? 0 : 100
  deployment_maximum_percent         = var.uat_shared_task_enabled || var.uat_retired ? 100 : 200
  wait_for_steady_state              = false

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  network_configuration {
    assign_public_ip = true
    security_groups  = [aws_security_group.backend.id]
    subnets          = values(aws_subnet.public)[*].id
  }

  service_registries {
    registry_arn   = aws_service_discovery_service.backend.arn
    container_name = "backend"
    container_port = 8080
  }

  lifecycle {
    ignore_changes = [desired_count, task_definition]
  }

  depends_on = [
    aws_efs_mount_target.private_data
  ]
}

locals {
  backend_containers = [
    {
      name       = "backend"
      image      = "${aws_ecr_repository.backend.repository_url}:bootstrap"
      essential  = true
      memory     = 1792
      entryPoint = ["java", "-Xms64m", "-Xmx224m", "-XX:MaxMetaspaceSize=176m", "-XX:ReservedCodeCacheSize=48m", "-XX:+UseSerialGC", "-Xss512k", "-jar", "/app/app.jar"]
      portMappings = [
        {
          name          = "http"
          containerPort = 8080
          hostPort      = 8080
          protocol      = "tcp"
          appProtocol   = "http"
        }
      ]
      environment = concat(local.backend_environment, [
        { name = "SERVER_TOMCAT_THREADS_MAX", value = "20" },
        { name = "SERVER_TOMCAT_THREADS_MINSPARE", value = "2" }
      ])
      secrets = concat([
        { name = "DB_USERNAME", valueFrom = var.main_runtime_enforced ? "${local.main_runtime_parameters}/DB_USERNAME" : "${aws_secretsmanager_secret.backend.arn}:DB_USERNAME::" },
        { name = "DB_PASSWORD", valueFrom = var.main_runtime_enforced ? "${local.main_runtime_parameters}/DB_PASSWORD" : "${aws_secretsmanager_secret.backend.arn}:DB_PASSWORD::" },
        { name = "AUTH_JWT_SECRET", valueFrom = "${aws_secretsmanager_secret.backend.arn}:AUTH_JWT_SECRET::" },
        { name = "SIGNATURE_STORAGE_ENCRYPTION_KEY_BASE64", valueFrom = "${aws_secretsmanager_secret.backend.arn}:SIGNATURE_STORAGE_ENCRYPTION_KEY_BASE64::" }
      ], local.invitation_smtp_secrets)
      mountPoints = [
        {
          sourceVolume  = "private-data"
          containerPath = "/var/lib/pharmnote/private-data"
          readOnly      = false
        },
        {
          sourceVolume  = "tmp"
          containerPath = "/tmp"
          readOnly      = false
        }
      ]
      readonlyRootFilesystem = local.backend_readonly_root_filesystem
      linuxParameters = {
        initProcessEnabled = true
      }
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.backend.name
          awslogs-region        = var.aws_region
          awslogs-stream-prefix = "backend"
        }
      }
      healthCheck = {
        command     = ["CMD-SHELL", "wget -q -O - http://localhost:8080/actuator/health/readiness >/dev/null || exit 1"]
        interval    = 30
        timeout     = 5
        retries     = 6
        startPeriod = 300
      }
    },
    {
      name                   = local.rds_tunnel_container_name
      memoryReservation      = 16
      image                  = local.rds_tunnel_image
      essential              = false
      command                = ["/bin/sh", "-c", "trap : TERM INT; sleep infinity & wait"]
      readonlyRootFilesystem = local.rds_tunnel_readonly_root_filesystem
      linuxParameters = {
        initProcessEnabled = true
      }
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.backend.name
          awslogs-region        = var.aws_region
          awslogs-stream-prefix = "rds-tunnel"
        }
      }
    }
  ]
}
