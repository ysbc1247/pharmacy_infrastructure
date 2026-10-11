variable "uat_shared_task_enabled" {
  description = "Run main and UAT in one approved 512 CPU/2048 MiB task; explicitly shares IAM, network and failure domain."
  type        = bool
  default     = false
}

variable "uat_shared_routing_enabled" {
  description = "Route UAT to the shared task only after its two runtimes have been verified."
  type        = bool
  default     = false
}

variable "uat_shared_image_digest" {
  description = "Scanned immutable backend image for the cohosted UAT container; main deployment preserves this pin."
  type        = string
  default     = ""
}

locals {
  shared_gateway_image  = "nginxinc/nginx-unprivileged@sha256:3af0c10d960cc2502427fe1219c52989d309e7d65596869c60a34fd2fa2406f0"
  shared_gateway_config = file("${path.module}/shared-gateway.conf")
  # Keep backend:8080 registered with ECS/Cloud Map. awsvpc containers share the
  # socket namespace: nginx owns ingress 8080; the JVM moves to loopback 8081.
  shared_containers = concat([
    merge(local.backend_containers[0], {
      memory     = 960
      entryPoint = ["java", "-Xms64m", "-Xmx224m", "-XX:MaxMetaspaceSize=176m", "-XX:ReservedCodeCacheSize=48m", "-XX:+UseSerialGC", "-Xss512k", "-jar", "/app/app.jar"]
      environment = concat(local.backend_environment, [
        { name = "SERVER_PORT", value = "8081" },
        { name = "SERVER_ADDRESS", value = "127.0.0.1" },
        { name = "SERVER_TOMCAT_THREADS_MAX", value = "20" },
        { name = "SERVER_TOMCAT_THREADS_MINSPARE", value = "2" }
      ])
      healthCheck = merge(local.backend_containers[0].healthCheck, {
        command = ["CMD-SHELL", "wget -q -O - http://127.0.0.1:8081/actuator/health/readiness >/dev/null || exit 1"]
        # Two cold JVMs share 0.5 vCPU. The measured main startup was 269s;
        # permit warmup before counting failures, without buying more CPU.
        startPeriod = 300
        retries     = 6
      })
    }),
    # The managed SSM agent needs burst memory during operator sessions. Keep a
    # soft reservation; the task-wide 2048 MiB limit still caps all usage.
    merge(local.backend_containers[1], { memoryReservation = 16 })
    ], var.uat_enabled ? [
    merge(jsondecode(aws_ecs_task_definition.uat[0].container_definitions)[0], {
      name   = "uat-backend"
      image  = "${aws_ecr_repository.backend.repository_url}@${var.uat_shared_image_digest}"
      memory = 896
      # Essential means ECS replaces the shared task if UAT exits, instead of
      # leaving a permanently dead sidecar behind a healthy main service.
      essential    = true
      portMappings = []
      entryPoint   = ["java", "-Xms32m", "-Xmx128m", "-XX:MaxMetaspaceSize=160m", "-XX:ReservedCodeCacheSize=32m", "-XX:+UseSerialGC", "-Xss512k", "-jar", "/app/app.jar"]
      environment = concat(jsondecode(aws_ecs_task_definition.uat[0].container_definitions)[0].environment, [
        { name = "SERVER_PORT", value = "8082" },
        { name = "SERVER_ADDRESS", value = "127.0.0.1" },
        { name = "SERVER_TOMCAT_THREADS_MAX", value = "10" },
        { name = "SERVER_TOMCAT_THREADS_MINSPARE", value = "1" }
      ])
      mountPoints = [
        { sourceVolume = "uat-private-data", containerPath = "/var/lib/pharmnote/private-data", readOnly = false },
        { sourceVolume = "uat-tmp", containerPath = "/tmp", readOnly = false }
      ]
      healthCheck = {
        command  = ["CMD-SHELL", "wget -q -O - http://127.0.0.1:8082/actuator/health/readiness >/dev/null || exit 1"]
        interval = 30, timeout = 5, retries = 6, startPeriod = 300
      }
    })
    ] : [], [{
      # Fargate empty volumes start root-owned. The public nginx image has no
      # Dockerfile VOLUME metadata, so initialize only its private scratch dir.
      name                   = "gateway-init"
      image                  = local.rds_tunnel_image
      essential              = false
      memory                 = 16
      user                   = "0:0"
      readonlyRootFilesystem = true
      entryPoint             = ["/bin/sh", "-ec"]
      command                = ["chown 101:101 /gateway-tmp; chmod 700 /gateway-tmp"]
      mountPoints            = [{ sourceVolume = "gateway-tmp", containerPath = "/gateway-tmp", readOnly = false }]
      linuxParameters        = { initProcessEnabled = true }
      }, {
      name                   = "gateway"
      image                  = local.shared_gateway_image
      essential              = true
      memory                 = 32
      user                   = "101:101"
      readonlyRootFilesystem = true
      entryPoint             = ["/bin/sh", "-ec"]
      command                = ["printf '%s' \"$NGINX_CONFIG\" > /tmp/nginx.conf; exec nginx -c /tmp/nginx.conf -g 'daemon off;'"]
      environment            = [{ name = "NGINX_CONFIG", value = local.shared_gateway_config }]
      mountPoints            = [{ sourceVolume = "gateway-tmp", containerPath = "/tmp", readOnly = false }]
      dependsOn              = [{ containerName = "gateway-init", condition = "SUCCESS" }]
      linuxParameters        = { initProcessEnabled = true }
      healthCheck = {
        command  = ["CMD-SHELL", "wget -q -O - http://127.0.0.1:8080/gateway-health >/dev/null || exit 1"]
        interval = 30, timeout = 5, retries = 3, startPeriod = 10
      }
      logConfiguration = {
        logDriver = "awslogs"
        options   = { awslogs-group = aws_cloudwatch_log_group.backend.name, awslogs-region = var.aws_region, awslogs-stream-prefix = "gateway" }
      }
  }])
}

resource "aws_iam_role_policy" "shared_uat_parameters" {
  count = var.uat_shared_task_enabled ? 1 : 0
  name  = "inject-current-uat-generation"
  role  = aws_iam_role.ecs_execution.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow", Action = ["ssm:GetParameters"],
      Resource = [for name in local.uat_secret_names : "${local.parameter_arn_prefix}${local.uat_parameter_prefix}/${name}"]
    }]
  })
}
