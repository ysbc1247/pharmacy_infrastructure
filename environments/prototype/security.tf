resource "aws_security_group" "api_gateway_vpc_link" {
  name        = "${local.name}-api-gateway-link"
  description = "API Gateway VPC Link to private ECS service discovery targets"
  vpc_id      = aws_vpc.main.id

  egress {
    description = "VPC Link to backend tasks"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  tags = { Name = "${local.name}-api-gateway-link" }
}

resource "aws_security_group" "backend" {
  name        = "${local.name}-backend"
  description = "ECS backend reachable only from the API Gateway VPC Link"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "Spring Boot from API Gateway VPC Link"
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.api_gateway_vpc_link.id]
  }

  egress {
    description = "HTTPS dependency and AWS API access"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  dynamic "egress" {
    for_each = local.invitation_smtp_enabled ? [local.invitation_smtp_port] : []
    content {
      description = "Authenticated invitation SMTP with required TLS"
      from_port   = egress.value
      to_port     = egress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  egress {
    description = "PostgreSQL in the VPC"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "EFS in the VPC"
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "VPC DNS over UDP"
    from_port   = 53
    to_port     = 53
    protocol    = "udp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "VPC DNS over TCP"
    from_port   = 53
    to_port     = 53
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  tags = { Name = "${local.name}-backend" }
}

resource "aws_security_group" "database" {
  name        = "${local.name}-database"
  description = "PostgreSQL reachable only from the ECS backend"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "PostgreSQL from backend"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.backend.id]
  }

  dynamic "ingress" {
    for_each = var.uat_enabled ? [1] : []
    content {
      description     = "PostgreSQL from the isolated UAT service"
      from_port       = 5432
      to_port         = 5432
      protocol        = "tcp"
      security_groups = [aws_security_group.uat[0].id]
    }
  }

  tags = { Name = "${local.name}-database" }
}

resource "aws_security_group" "efs" {
  name        = "${local.name}-efs"
  description = "EFS mount reachable only from the ECS backend"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "NFS from backend"
    from_port       = 2049
    to_port         = 2049
    protocol        = "tcp"
    security_groups = [aws_security_group.backend.id]
  }

  dynamic "ingress" {
    for_each = var.uat_enabled ? [1] : []
    content {
      description     = "NFS from isolated UAT generation access points"
      from_port       = 2049
      to_port         = 2049
      protocol        = "tcp"
      security_groups = [aws_security_group.uat[0].id]
    }
  }

  tags = { Name = "${local.name}-efs" }
}
