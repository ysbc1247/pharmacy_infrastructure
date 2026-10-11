resource "aws_route53_record" "uat_frontend_certificate_validation" {
  count           = var.uat_enabled ? 1 : 0
  allow_overwrite = true
  zone_id         = local.route53_zone_id
  name            = one([for o in aws_acm_certificate.frontend[0].domain_validation_options : o.resource_record_name if o.domain_name == local.uat_frontend_domain])
  type            = one([for o in aws_acm_certificate.frontend[0].domain_validation_options : o.resource_record_type if o.domain_name == local.uat_frontend_domain])
  ttl             = 300
  records         = [one([for o in aws_acm_certificate.frontend[0].domain_validation_options : o.resource_record_value if o.domain_name == local.uat_frontend_domain])]
}

resource "aws_cloudwatch_log_group" "uat_api" {
  count             = var.uat_enabled ? 1 : 0
  name              = "/aws/api-gateway/${local.uat_name}"
  retention_in_days = 7
}

resource "aws_apigatewayv2_api" "uat" {
  count         = var.uat_enabled ? 1 : 0
  name          = local.uat_name
  protocol_type = "HTTP"
  cors_configuration {
    allow_headers  = ["Authorization", "Content-Type", "Idempotency-Key", "If-Match", "X-Correlation-Id", "X-Tenant-Subdomain"]
    allow_methods  = ["DELETE", "GET", "OPTIONS", "PATCH", "POST", "PUT"]
    allow_origins  = local.uat_origins
    expose_headers = ["X-Correlation-Id"]
    max_age        = 3600
  }
}

resource "aws_apigatewayv2_integration" "uat" {
  count                  = var.uat_enabled ? 1 : 0
  api_id                 = aws_apigatewayv2_api.uat[0].id
  integration_type       = "HTTP_PROXY"
  integration_uri        = var.uat_shared_routing_enabled ? aws_service_discovery_service.backend.arn : aws_service_discovery_service.uat[0].arn
  integration_method     = "ANY"
  connection_type        = "VPC_LINK"
  connection_id          = aws_apigatewayv2_vpc_link.backend.id
  payload_format_version = "1.0"
  request_parameters     = { "overwrite:path" = "$request.path", "overwrite:header.X-Pharmnote-Runtime" = "uat" }
  lifecycle {
    precondition {
      condition     = !var.uat_shared_routing_enabled || var.uat_shared_task_enabled
      error_message = "Deploy and verify the shared task before switching UAT routing."
    }
  }
}

resource "aws_apigatewayv2_route" "uat" {
  count     = var.uat_enabled && !var.uat_retired ? 1 : 0
  api_id    = aws_apigatewayv2_api.uat[0].id
  route_key = "$default"
  target    = "integrations/${aws_apigatewayv2_integration.uat[0].id}"
}

resource "aws_apigatewayv2_stage" "uat" {
  count       = var.uat_enabled && !var.uat_retired ? 1 : 0
  api_id      = aws_apigatewayv2_api.uat[0].id
  name        = "$default"
  auto_deploy = true
  default_route_settings {
    detailed_metrics_enabled = false
    throttling_burst_limit   = 30
    throttling_rate_limit    = 10
  }
  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.uat_api[0].arn
    format = jsonencode({
      requestId = "$context.requestId", httpMethod = "$context.httpMethod",
      routeKey  = "$context.routeKey", status = "$context.status", responseLength = "$context.responseLength"
    })
  }
}

resource "aws_acm_certificate" "uat_api" {
  count             = var.uat_enabled ? 1 : 0
  domain_name       = local.uat_api_domain
  validation_method = "DNS"
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "uat_api_certificate_validation" {
  count           = var.uat_enabled ? 1 : 0
  allow_overwrite = true
  zone_id         = local.route53_zone_id
  name            = tolist(aws_acm_certificate.uat_api[0].domain_validation_options)[0].resource_record_name
  type            = tolist(aws_acm_certificate.uat_api[0].domain_validation_options)[0].resource_record_type
  ttl             = 300
  records         = [tolist(aws_acm_certificate.uat_api[0].domain_validation_options)[0].resource_record_value]
}

resource "aws_acm_certificate_validation" "uat_api" {
  count                   = var.uat_enabled ? 1 : 0
  certificate_arn         = aws_acm_certificate.uat_api[0].arn
  validation_record_fqdns = [aws_route53_record.uat_api_certificate_validation[0].fqdn]
}

resource "aws_apigatewayv2_domain_name" "uat" {
  count       = var.uat_enabled ? 1 : 0
  domain_name = local.uat_api_domain
  domain_name_configuration {
    certificate_arn = aws_acm_certificate_validation.uat_api[0].certificate_arn
    endpoint_type   = "REGIONAL"
    ip_address_type = "dualstack"
    security_policy = "TLS_1_2"
  }
}

resource "aws_apigatewayv2_api_mapping" "uat" {
  count       = var.uat_enabled && !var.uat_retired ? 1 : 0
  api_id      = aws_apigatewayv2_api.uat[0].id
  domain_name = aws_apigatewayv2_domain_name.uat[0].id
  stage       = aws_apigatewayv2_stage.uat[0].id
}

resource "aws_route53_record" "uat_api" {
  for_each = var.uat_enabled ? toset(["A", "AAAA"]) : toset([])
  zone_id  = local.route53_zone_id
  name     = local.uat_api_domain
  type     = each.key
  alias {
    name                   = aws_apigatewayv2_domain_name.uat[0].domain_name_configuration[0].target_domain_name
    zone_id                = aws_apigatewayv2_domain_name.uat[0].domain_name_configuration[0].hosted_zone_id
    evaluate_target_health = false
  }
}
