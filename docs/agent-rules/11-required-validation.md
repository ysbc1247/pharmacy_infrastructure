## Required validation

Before publishing infrastructure changes, run:

```bash
terraform fmt -check -recursive
terraform -chdir=bootstrap init -backend=false
terraform -chdir=bootstrap validate
terraform -chdir=bootstrap test
terraform -chdir=environments/prototype init -backend=false
terraform -chdir=environments/prototype validate
terraform -chdir=environments/prototype test
bash -n scripts/rds-tunnel.sh
./scripts/rds-tunnel.sh --help
scripts/tests/rds-tunnel.sh
```

Run `shellcheck scripts/rds-tunnel.sh`, the repository lint and security workflow, and `./scripts/rds-tunnel.sh check` against the intended AWS profile when available. The live check is read-only but requires an applied ECS Exec configuration. Record any check that cannot run rather than presenting it as passed.


