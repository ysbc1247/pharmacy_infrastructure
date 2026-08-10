resource "aws_cloudwatch_log_group" "backend" {
  name              = "/ecs/${local.name}-backend"
  retention_in_days = 14
}

resource "aws_ecs_cluster" "main" {
  name = local.name

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_ecs_task_definition" "backend" {
  family                   = "${local.name}-backend"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 512
  memory                   = 1024
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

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

  container_definitions = jsonencode([
    {
      name      = "backend"
      image     = "${aws_ecr_repository.backend.repository_url}:bootstrap"
      essential = true
      portMappings = [
        {
          name          = "http"
          containerPort = 8080
          hostPort      = 8080
          protocol      = "tcp"
          appProtocol   = "http"
        }
      ]
      environment = [
        { name = "SPRING_PROFILES_ACTIVE", value = "prod" },
        { name = "DB_URL", value = "jdbc:postgresql://${aws_db_instance.postgres.address}:5432/${var.database_name}" },
        { name = "DB_MIGRATION_CONTEXTS", value = "dev" },
        { name = "AUTH_JWT_ISSUER", value = "pharmnote-prototype" },
        { name = "TENANT_BASE_DOMAIN", value = "pharmnote.local" },
        { name = "TENANT_LOCAL_HEADER_ENABLED", value = "true" },
        { name = "CORS_ALLOWED_ORIGINS", value = "https://${aws_amplify_branch.main.branch_name}.${aws_amplify_app.web.default_domain}" },
        { name = "SIGNATURE_STORAGE_ROOT", value = "/var/lib/pharmnote/private-data" }
      ]
      secrets = [
        { name = "DB_USERNAME", valueFrom = "${aws_secretsmanager_secret.backend.arn}:DB_USERNAME::" },
        { name = "DB_PASSWORD", valueFrom = "${aws_secretsmanager_secret.backend.arn}:DB_PASSWORD::" },
        { name = "AUTH_JWT_SECRET", valueFrom = "${aws_secretsmanager_secret.backend.arn}:AUTH_JWT_SECRET::" },
        { name = "SIGNATURE_STORAGE_ENCRYPTION_KEY_BASE64", valueFrom = "${aws_secretsmanager_secret.backend.arn}:SIGNATURE_STORAGE_ENCRYPTION_KEY_BASE64::" }
      ]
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
      readonlyRootFilesystem = true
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
        retries     = 3
        startPeriod = 90
      }
    }
  ])
}

resource "aws_ecs_service" "backend" {
  name            = "backend"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.backend.arn
  desired_count   = 0
  launch_type     = "FARGATE"

  health_check_grace_period_seconds = 120
  wait_for_steady_state             = false

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  network_configuration {
    assign_public_ip = true
    security_groups  = [aws_security_group.backend.id]
    subnets          = values(aws_subnet.public)[*].id
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.backend.arn
    container_name   = "backend"
    container_port   = 8080
  }

  lifecycle {
    ignore_changes = [desired_count, task_definition]
  }

  depends_on = [
    aws_efs_mount_target.private_data,
    aws_lb_listener.http
  ]
}
