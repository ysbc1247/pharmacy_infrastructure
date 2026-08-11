resource "aws_efs_file_system" "private_data" {
  encrypted        = true
  performance_mode = "generalPurpose"
  throughput_mode  = "bursting"

  lifecycle_policy {
    transition_to_ia = "AFTER_30_DAYS"
  }

  lifecycle {
    prevent_destroy = true
  }

  tags = { Name = "${local.name}-private-data" }
}

resource "aws_efs_mount_target" "private_data" {
  for_each = aws_subnet.public

  file_system_id  = aws_efs_file_system.private_data.id
  subnet_id       = aws_subnet.private[each.key].id
  security_groups = [aws_security_group.efs.id]
}

resource "aws_efs_backup_policy" "private_data" {
  file_system_id = aws_efs_file_system.private_data.id

  backup_policy {
    status = "ENABLED"
  }
}

resource "aws_efs_access_point" "backend" {
  file_system_id = aws_efs_file_system.private_data.id

  posix_user {
    gid = 10001
    uid = 10001
  }

  root_directory {
    path = "/backend"

    creation_info {
      owner_gid   = 10001
      owner_uid   = 10001
      permissions = "0700"
    }
  }

  tags = { Name = "${local.name}-backend" }
}
