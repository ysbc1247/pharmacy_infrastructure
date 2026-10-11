locals {
  uat_evidence_bucket = "pharmnote-terraform-state-${data.aws_caller_identity.current.account_id}-${var.aws_region}"
}

resource "aws_ecr_repository" "uat_operator" {
  count                = var.uat_enabled ? 1 : 0
  name                 = "${local.uat_name}-operator"
  image_tag_mutability = "IMMUTABLE"
  image_scanning_configuration { scan_on_push = true }
  encryption_configuration { encryption_type = "AES256" }
}

resource "aws_ecr_lifecycle_policy" "uat_operator" {
  count      = var.uat_enabled ? 1 : 0
  repository = aws_ecr_repository.uat_operator[0].name
  policy = jsonencode({ rules = [{
    rulePriority = 1, description = "Keep five operator versions without evicting app rollback images",
    selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 5 },
    action       = { type = "expire" }
  }] })
}

data "aws_kms_alias" "uat_evidence" {
  count = var.uat_enabled ? 1 : 0
  name  = "alias/pharmnote-terraform-state"
}

resource "aws_iam_role" "uat_operator_execution" {
  count              = var.uat_enabled ? 1 : 0
  name               = "${local.uat_name}-operator-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_trust.json
}

resource "aws_iam_role_policy_attachment" "uat_operator_execution" {
  count      = var.uat_enabled ? 1 : 0
  role       = aws_iam_role.uat_operator_execution[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "uat_operator_secret" {
  count = var.uat_enabled ? 1 : 0
  name  = "explicit-owner-job-only"
  role  = aws_iam_role.uat_operator_execution[0].id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "secretsmanager:GetSecretValue", Resource = aws_secretsmanager_secret.backend.arn }]
  })
}

resource "aws_iam_role" "uat_operator" {
  count              = var.uat_enabled ? 1 : 0
  name               = "${local.uat_name}-operator"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_trust.json
}

resource "aws_iam_role" "uat_main_recovery" {
  count              = var.uat_enabled ? 1 : 0
  name               = "${local.uat_name}-main-recovery"
  assume_role_policy = aws_iam_role.uat_stop[0].assume_role_policy
}

resource "aws_iam_role_policy" "uat_main_recovery" {
  count = var.uat_enabled ? 1 : 0
  name  = "restore-main-capacity-only"
  role  = aws_iam_role.uat_main_recovery[0].id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "ecs:UpdateService", Resource = aws_ecs_service.backend.arn }]
  })
}

resource "aws_iam_role_policy" "uat_operator" {
  count = var.uat_enabled ? 1 : 0
  name  = "guarded-uat-data-and-lifecycle"
  role  = aws_iam_role.uat_operator[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["ecs:DescribeServices", "ecs:UpdateService"], Resource = [aws_ecs_service.backend.id, aws_ecs_service.uat[0].id] },
      { Effect = "Allow", Action = ["ecs:DescribeTaskDefinition", "ecs:RegisterTaskDefinition"], Resource = "*" },
      { Effect = "Allow", Action = ["ecr:DescribeImages", "ecr:DescribeImageScanFindings"], Resource = aws_ecr_repository.backend.arn },
      { Effect = "Allow", Action = "cloudwatch:GetMetricData", Resource = "*" },
      {
        Effect    = "Allow", Action = "iam:PassRole", Resource = [aws_iam_role.uat_execution[0].arn, aws_iam_role.uat_task[0].arn],
        Condition = { StringEquals = { "iam:PassedToService" = "ecs-tasks.amazonaws.com" } }
      },
      {
        Effect    = "Allow", Action = "iam:PassRole", Resource = aws_iam_role.uat_stop[0].arn,
        Condition = { StringEquals = { "iam:PassedToService" = "scheduler.amazonaws.com" } }
      },
      {
        Effect   = "Allow", Action = ["scheduler:CreateSchedule", "scheduler:GetSchedule", "scheduler:DeleteSchedule"],
        Resource = "arn:${data.aws_partition.current.partition}:scheduler:${var.aws_region}:${data.aws_caller_identity.current.account_id}:schedule/${local.uat_name}/stop-*"
      },
      {
        Effect   = "Allow", Action = "scheduler:GetSchedule",
        Resource = "arn:${data.aws_partition.current.partition}:scheduler:${var.aws_region}:${data.aws_caller_identity.current.account_id}:schedule/${local.uat_name}/recover-*"
      },
      {
        Effect   = "Allow", Action = ["ssm:GetParameter", "ssm:PutParameter"],
        Resource = ["${local.parameter_arn_prefix}/${local.name}/uat/*", "${local.main_runtime_parameters}/*"]
      },
      {
        Effect   = "Allow", Action = ["s3:GetObject", "s3:PutObject"],
        Resource = "arn:${data.aws_partition.current.partition}:s3:::${local.uat_evidence_bucket}/prototype/uat/*"
      },
      {
        Effect = "Allow", Action = ["kms:Decrypt", "kms:GenerateDataKey"], Resource = data.aws_kms_alias.uat_evidence[0].target_key_arn,
        Condition = {
          StringEquals = { "kms:ViaService" = "s3.${var.aws_region}.amazonaws.com" },
          StringLike   = { "kms:EncryptionContext:aws:s3:arn" = ["arn:aws:s3:::${local.uat_evidence_bucket}", "arn:aws:s3:::${local.uat_evidence_bucket}/prototype/uat/*"] }
        }
      },
      {
        Effect    = "Allow", Action = "elasticfilesystem:ClientMount", Resource = aws_efs_file_system.private_data.arn,
        Condition = { StringEquals = { "elasticfilesystem:AccessPointArn" = [aws_efs_access_point.backend.arn, aws_efs_access_point.uat[var.uat_clone_id].arn] } }
      },
      {
        Effect    = "Allow", Action = "elasticfilesystem:ClientWrite", Resource = aws_efs_file_system.private_data.arn,
        Condition = { StringEquals = { "elasticfilesystem:AccessPointArn" = aws_efs_access_point.uat[var.uat_clone_id].arn } }
      }
    ]
  })
}

resource "aws_efs_file_system_policy" "uat_isolation" {
  count          = var.uat_enabled ? 1 : 0
  file_system_id = aws_efs_file_system.private_data.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      {
        Sid       = "DenyUnencryptedNfs", Effect = "Deny", Principal = "*", Action = "elasticfilesystem:Client*", Resource = aws_efs_file_system.private_data.arn,
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
      {
        Sid       = "DenyAnonymousAndUnknownClients", Effect = "Deny", Principal = "*", Action = "elasticfilesystem:Client*", Resource = aws_efs_file_system.private_data.arn,
        Condition = { ArnNotEquals = { "aws:PrincipalArn" = [aws_iam_role.ecs_task.arn, aws_iam_role.uat_task[0].arn, aws_iam_role.uat_operator[0].arn] } }
      },
      {
        Sid       = "OperatorCannotWriteMain", Effect = "Deny", Principal = { AWS = aws_iam_role.uat_operator[0].arn }, Action = "elasticfilesystem:ClientWrite", Resource = aws_efs_file_system.private_data.arn,
        Condition = { StringNotEquals = { "elasticfilesystem:AccessPointArn" = aws_efs_access_point.uat[var.uat_clone_id].arn } }
      }
      ], [for client in [
        { role = aws_iam_role.ecs_task.arn, point = concat([aws_efs_access_point.backend.arn], var.uat_shared_task_enabled ? [aws_efs_access_point.uat[var.uat_clone_id].arn] : []) },
        { role = aws_iam_role.uat_task[0].arn, point = [aws_efs_access_point.uat[var.uat_clone_id].arn] }
        ] : {
        Effect    = "Deny", Principal = { AWS = client.role }, Action = "elasticfilesystem:Client*", Resource = aws_efs_file_system.private_data.arn,
        Condition = { StringNotEquals = { "elasticfilesystem:AccessPointArn" = client.point } }
    }])
  })
}

resource "aws_ecs_task_definition" "uat_operator" {
  count                    = var.uat_enabled ? 1 : 0
  family                   = "${local.uat_name}-operator"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 512
  memory                   = 1024
  execution_role_arn       = aws_iam_role.uat_operator_execution[0].arn
  task_role_arn            = aws_iam_role.uat_operator[0].arn
  dynamic "volume" {
    for_each = { main = aws_efs_access_point.backend.id, uat = aws_efs_access_point.uat[var.uat_clone_id].id }
    content {
      name = volume.key
      efs_volume_configuration {
        file_system_id     = aws_efs_file_system.private_data.id
        transit_encryption = "ENABLED"
        authorization_config {
          access_point_id = volume.value
          iam             = "ENABLED"
        }
      }
    }
  }
  volume { name = "tmp" }
  container_definitions = jsonencode([{
    name                   = "operator", image = "${aws_ecr_repository.uat_operator[0].repository_url}:bootstrap", essential = true,
    readonlyRootFilesystem = true,
    linuxParameters        = { initProcessEnabled = true },
    environment = [
      { name = "AWS_REGION", value = var.aws_region },
      { name = "EXPECTED_AWS_ACCOUNT", value = data.aws_caller_identity.current.account_id },
      { name = "PGHOST", value = aws_db_instance.postgres.address },
      { name = "PGPORT", value = "5432" },
      { name = "UAT_CLONE_ID", value = var.uat_clone_id },
      { name = "EVIDENCE_BUCKET", value = local.uat_evidence_bucket },
      { name = "UAT_SHARED_TASK_ENABLED", value = tostring(var.uat_shared_task_enabled) },
      { name = "UAT_RETIRED", value = tostring(var.uat_retired) },
      { name = "UAT_TEMPLATE_TASK_DEFINITION", value = aws_ecs_task_definition.uat[0].arn },
      { name = "UAT_STOP_ROLE", value = aws_iam_role.uat_stop[0].arn }
    ],
    secrets = [{ name = "MAIN_SECRET_JSON", valueFrom = aws_secretsmanager_secret.backend.arn }],
    mountPoints = [
      { sourceVolume = "main", containerPath = "/mnt/main", readOnly = true },
      { sourceVolume = "uat", containerPath = "/mnt/uat", readOnly = false },
      { sourceVolume = "tmp", containerPath = "/tmp", readOnly = false }
    ],
    logConfiguration = {
      logDriver = "awslogs", options = { awslogs-group = aws_cloudwatch_log_group.uat[0].name, awslogs-region = var.aws_region, awslogs-stream-prefix = "operator" }
    }
  }])
}

output "uat_operator" {
  description = "Protected one-off operator configuration; never a standing ECS service."
  value = var.uat_enabled ? {
    task_definition  = aws_ecs_task_definition.uat_operator[0].arn,
    recovery_role    = aws_iam_role.uat_main_recovery[0].arn,
    evidence_bucket  = local.uat_evidence_bucket
    image_repository = aws_ecr_repository.uat_operator[0].repository_url
  } : null
}
