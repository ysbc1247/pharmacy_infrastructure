resource "aws_amplify_app" "web" {
  name        = "${local.name}-web"
  description = "PharmNote prototype Vite web application"
  platform    = "WEB"

  custom_rule {
    source = "</^[^.]+$|\\.(?!(css|gif|ico|jpg|jpeg|js|png|txt|svg|woff|woff2|ttf|map|json|webp)$)([^.]+$)/>"
    status = "200"
    target = "/index.html"
  }

  enable_branch_auto_build = false
}

resource "aws_amplify_branch" "main" {
  app_id      = aws_amplify_app.web.id
  branch_name = "main"
  description = "Reviewed production branch deployed by GitHub Actions"
  stage       = "PRODUCTION"

  enable_auto_build = false
}
