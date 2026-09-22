resource "aws_iam_role" "main_migration" {
  count              = var.uat_enabled ? 1 : 0
  name               = "${local.name}-main-migration"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_trust.json
}

resource "aws_ecs_task_definition" "main_migration" {
  count                    = var.uat_enabled ? 1 : 0
  family                   = "${local.name}-main-migration"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 512
  memory                   = 1024
  execution_role_arn       = aws_iam_role.uat_operator_execution[0].arn
  task_role_arn            = aws_iam_role.main_migration[0].arn
  volume { name = "tmp" }
  container_definitions = jsonencode([{
    name                   = "migration", image = "${aws_ecr_repository.backend.repository_url}:bootstrap", essential = true,
    readonlyRootFilesystem = true,
    linuxParameters        = { initProcessEnabled = true },
    entryPoint = [
      "java", "-XX:MaxRAMPercentage=75.0", "-Dloader.main=com.pharmacy.backend.config.MainDatabaseMigration",
      "-cp", "/app/app.jar", "org.springframework.boot.loader.launch.PropertiesLauncher"
    ],
    command = [],
    environment = [
      { name = "DB_MIGRATION_URL", value = "jdbc:postgresql://${aws_db_instance.postgres.address}:5432/pharmnote?sslmode=require" },
      { name = "DB_MIGRATION_CONTEXTS", value = "dev" }
    ],
    secrets = [
      { name = "DB_MIGRATION_USERNAME", valueFrom = "${aws_secretsmanager_secret.backend.arn}:DB_USERNAME::" },
      { name = "DB_MIGRATION_PASSWORD", valueFrom = "${aws_secretsmanager_secret.backend.arn}:DB_PASSWORD::" }
    ],
    mountPoints = [{ sourceVolume = "tmp", containerPath = "/tmp", readOnly = false }],
    logConfiguration = {
      logDriver = "awslogs", options = { awslogs-group = aws_cloudwatch_log_group.uat[0].name, awslogs-region = var.aws_region, awslogs-stream-prefix = "main-migration" }
    }
  }])
}

resource "aws_iam_role_policy" "backend_main_migration" {
  count = var.uat_enabled ? 1 : 0
  name  = "run-explicit-main-migration"
  role  = aws_iam_role.backend_deploy.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow", Action = "ecs:RunTask",
        Resource  = "arn:aws:ecs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:task-definition/${local.name}-main-migration:*",
        Condition = { ArnEquals = { "ecs:cluster" = aws_ecs_cluster.main.arn } }
      },
      {
        Effect   = "Allow", Action = ["ecs:DescribeTasks", "ecs:StopTask"],
        Resource = "arn:aws:ecs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:task/${local.name}/*"
      },
      {
        Effect    = "Allow", Action = "iam:PassRole", Resource = [aws_iam_role.uat_operator_execution[0].arn, aws_iam_role.main_migration[0].arn],
        Condition = { StringEquals = { "iam:PassedToService" = "ecs-tasks.amazonaws.com" } }
      }
    ]
  })
}
