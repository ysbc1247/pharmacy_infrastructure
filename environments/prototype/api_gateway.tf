resource "aws_apigatewayv2_vpc_link" "backend" {
  name               = "${local.name}-backend"
  security_group_ids = [aws_security_group.api_gateway_vpc_link.id]
  subnet_ids         = values(aws_subnet.private)[*].id
}

resource "aws_cloudwatch_log_group" "api_gateway" {
  name              = "/aws/api-gateway/${local.name}-backend"
  retention_in_days = 14
}

resource "aws_apigatewayv2_api" "backend" {
  name          = "${local.name}-backend"
  protocol_type = "HTTP"

  cors_configuration {
    allow_headers  = ["Authorization", "Content-Type", "Idempotency-Key", "If-Match", "X-Correlation-Id", "X-Tenant-Subdomain"]
    allow_methods  = ["DELETE", "GET", "OPTIONS", "PATCH", "POST", "PUT"]
    allow_origins  = local.frontend_origins
    expose_headers = ["X-Correlation-Id", "Content-Disposition"]
    max_age        = 3600
  }

  lifecycle {
    precondition {
      condition     = var.frontend_subdomain != var.api_subdomain
      error_message = "frontend_subdomain and api_subdomain must be different DNS labels."
    }
  }
}

resource "aws_apigatewayv2_integration" "backend" {
  api_id                 = aws_apigatewayv2_api.backend.id
  integration_type       = "HTTP_PROXY"
  integration_uri        = aws_service_discovery_service.backend.arn
  integration_method     = "ANY"
  connection_type        = "VPC_LINK"
  connection_id          = aws_apigatewayv2_vpc_link.backend.id
  payload_format_version = "1.0"

  request_parameters = {
    "overwrite:path"                       = "$request.path"
    "overwrite:header.X-Pharmnote-Runtime" = "main"
  }
}

resource "aws_apigatewayv2_route" "default" {
  api_id    = aws_apigatewayv2_api.backend.id
  route_key = "$default"
  target    = "integrations/${aws_apigatewayv2_integration.backend.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.backend.id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    detailed_metrics_enabled = false
    throttling_burst_limit   = 100
    throttling_rate_limit    = 50
  }


  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_gateway.arn
    format = jsonencode({
      requestId        = "$context.requestId"
      sourceIp         = "$context.identity.sourceIp"
      requestTime      = "$context.requestTime"
      httpMethod       = "$context.httpMethod"
      routeKey         = "$context.routeKey"
      status           = "$context.status"
      protocol         = "$context.protocol"
      responseLength   = "$context.responseLength"
      integrationError = "$context.integrationErrorMessage"
    })
  }
}
