terraform {
  backend "s3" {
    key          = "prototype/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}
