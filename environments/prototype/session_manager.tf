resource "aws_ssm_document" "session_manager_preferences" {
  name            = "SSM-SessionManagerRunShell"
  document_type   = "Session"
  document_format = "JSON"

  content = jsonencode({
    schemaVersion = "1.0"
    description   = "PharmNote prototype Session Manager preferences"
    sessionType   = "Standard_Stream"
    inputs = {
      idleSessionTimeout = "60"
      maxSessionDuration = "360"
    }
  })
}
