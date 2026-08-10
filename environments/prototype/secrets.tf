resource "random_password" "database" {
  length           = 32
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

resource "random_password" "jwt" {
  length  = 64
  special = false
}

resource "random_bytes" "signature_encryption" {
  length = 32
}

resource "aws_secretsmanager_secret" "backend" {
  name                    = "${local.name}/backend"
  description             = "Prototype database and application secrets injected into ECS."
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret_version" "backend" {
  secret_id = aws_secretsmanager_secret.backend.id
  secret_string = jsonencode({
    DB_USERNAME                             = var.database_username
    DB_PASSWORD                             = random_password.database.result
    AUTH_JWT_SECRET                         = random_password.jwt.result
    SIGNATURE_STORAGE_ENCRYPTION_KEY_BASE64 = random_bytes.signature_encryption.base64
  })
}
