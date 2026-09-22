resource "aws_route53_zone" "public" {
  count = local.create_route53_zone ? 1 : 0

  name    = var.domain_name
  comment = "Public DNS for ${local.name}"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_acm_certificate" "frontend" {
  count    = local.custom_domain_enabled ? 1 : 0
  provider = aws.us_east_1

  domain_name = local.frontend_domain_name
  subject_alternative_names = concat(
    local.tenant_frontend_domain_name != "" ? [local.tenant_frontend_domain_name] : [],
    var.uat_enabled ? [local.uat_frontend_domain] : [],
  )
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "frontend_certificate_validation" {
  count = local.custom_domain_enabled ? 1 : 0

  allow_overwrite = true
  zone_id         = local.route53_zone_id
  name = one([
    for option in aws_acm_certificate.frontend[0].domain_validation_options : option.resource_record_name
    if option.domain_name == local.frontend_domain_name
  ])
  type = one([
    for option in aws_acm_certificate.frontend[0].domain_validation_options : option.resource_record_type
    if option.domain_name == local.frontend_domain_name
  ])
  ttl = 300
  records = [one([
    for option in aws_acm_certificate.frontend[0].domain_validation_options : option.resource_record_value
    if option.domain_name == local.frontend_domain_name
  ])]
}

resource "aws_route53_record" "tenant_frontend_certificate_validation" {
  count = local.tenant_frontend_domain_name != "" ? 1 : 0

  allow_overwrite = true
  zone_id         = local.route53_zone_id
  name = one([
    for option in aws_acm_certificate.frontend[0].domain_validation_options : option.resource_record_name
    if option.domain_name == local.tenant_frontend_domain_name
  ])
  type = one([
    for option in aws_acm_certificate.frontend[0].domain_validation_options : option.resource_record_type
    if option.domain_name == local.tenant_frontend_domain_name
  ])
  ttl = 300
  records = [one([
    for option in aws_acm_certificate.frontend[0].domain_validation_options : option.resource_record_value
    if option.domain_name == local.tenant_frontend_domain_name
  ])]
}

resource "aws_acm_certificate_validation" "frontend" {
  count    = local.custom_domain_enabled ? 1 : 0
  provider = aws.us_east_1

  certificate_arn = aws_acm_certificate.frontend[0].arn
  validation_record_fqdns = concat(
    [aws_route53_record.frontend_certificate_validation[0].fqdn],
    local.tenant_frontend_domain_name != "" ? [aws_route53_record.tenant_frontend_certificate_validation[0].fqdn] : [],
    var.uat_enabled ? [aws_route53_record.uat_frontend_certificate_validation[0].fqdn] : [],
  )
}

resource "aws_amplify_domain_association" "web" {
  count = local.custom_domain_enabled ? 1 : 0

  app_id                = aws_amplify_app.web.id
  domain_name           = var.domain_name
  wait_for_verification = true

  certificate_settings {
    type                   = "CUSTOM"
    custom_certificate_arn = aws_acm_certificate_validation.frontend[0].certificate_arn
  }

  sub_domain {
    branch_name = aws_amplify_branch.main.branch_name
    prefix      = var.frontend_subdomain
  }

  dynamic "sub_domain" {
    for_each = var.uat_enabled ? [1] : []
    content {
      branch_name = aws_amplify_branch.uat[0].branch_name
      prefix      = "uat"
    }
  }

  dynamic "sub_domain" {
    for_each = local.tenant_frontend_domain_name != "" ? [var.tenant_frontend_subdomain] : []

    content {
      branch_name = aws_amplify_branch.main.branch_name
      prefix      = sub_domain.value
    }
  }
}

resource "aws_acm_certificate" "api" {
  count = local.custom_domain_enabled ? 1 : 0

  domain_name       = local.api_domain_name
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "api_certificate_validation" {
  count = local.custom_domain_enabled ? 1 : 0

  allow_overwrite = true
  zone_id         = local.route53_zone_id
  name            = tolist(aws_acm_certificate.api[0].domain_validation_options)[0].resource_record_name
  type            = tolist(aws_acm_certificate.api[0].domain_validation_options)[0].resource_record_type
  ttl             = 300
  records         = [tolist(aws_acm_certificate.api[0].domain_validation_options)[0].resource_record_value]
}

resource "aws_acm_certificate_validation" "api" {
  count = local.custom_domain_enabled ? 1 : 0

  certificate_arn         = aws_acm_certificate.api[0].arn
  validation_record_fqdns = [aws_route53_record.api_certificate_validation[0].fqdn]
}

resource "aws_apigatewayv2_domain_name" "backend" {
  count = local.custom_domain_enabled ? 1 : 0

  domain_name = local.api_domain_name

  domain_name_configuration {
    certificate_arn = aws_acm_certificate_validation.api[0].certificate_arn
    endpoint_type   = "REGIONAL"
    ip_address_type = "dualstack"
    security_policy = "TLS_1_2"
  }
}

resource "aws_apigatewayv2_api_mapping" "backend" {
  count = local.custom_domain_enabled ? 1 : 0

  api_id      = aws_apigatewayv2_api.backend.id
  domain_name = aws_apigatewayv2_domain_name.backend[0].id
  stage       = aws_apigatewayv2_stage.default.id
}

resource "aws_route53_record" "api_ipv4" {
  count = local.custom_domain_enabled ? 1 : 0

  zone_id = local.route53_zone_id
  name    = local.api_domain_name
  type    = "A"

  alias {
    name                   = aws_apigatewayv2_domain_name.backend[0].domain_name_configuration[0].target_domain_name
    zone_id                = aws_apigatewayv2_domain_name.backend[0].domain_name_configuration[0].hosted_zone_id
    evaluate_target_health = false
  }
}

resource "aws_route53_record" "api_ipv6" {
  count = local.custom_domain_enabled ? 1 : 0

  zone_id = local.route53_zone_id
  name    = local.api_domain_name
  type    = "AAAA"

  alias {
    name                   = aws_apigatewayv2_domain_name.backend[0].domain_name_configuration[0].target_domain_name
    zone_id                = aws_apigatewayv2_domain_name.backend[0].domain_name_configuration[0].hosted_zone_id
    evaluate_target_health = false
  }
}
