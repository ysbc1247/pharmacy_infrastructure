# Private RDS access from a local Mac

Status: operational contract for the PharmNote prototype as of 2026-08-22.

PharmNote PostgreSQL is intentionally private. It has no public route or public security-group ingress. Local access uses AWS Systems Manager port forwarding through a writable, non-essential `rds-tunnel` sidecar in the running ECS backend task, which already has the only approved security-group path to RDS. The application container remains read-only and the tunnel sidecar receives no application secrets or persistent mounts. This avoids a bastion host, VPN, NAT Gateway, SSH key, and public database endpoint.

## Connection settings

| Client field | Value |
| --- | --- |
| AWS profile | Owner: `theokim-personal`; invited operator: `pharmnote-tunnel` |
| AWS region | `ap-northeast-2` |
| Host after the tunnel starts | `127.0.0.1` |
| Local port | `35432` |
| Database | `pharmnote` |
| Username | `pharmnote_app` |
| Password | Key `DB_PASSWORD` in Secrets Manager secret `pharmnote-prototype/backend` |
| SSL mode | `require` |

The RDS hostname and password are discovered at runtime and are not committed. The script also verifies that the RDS master username matches the secret before it opens a tunnel.

Invited operators must follow the [teammate setup README](teammate/README.md). Their dedicated IAM identity and tunnel permissions are persistent and remain available until the operator is deliberately removed from Terraform. For each work session, they authenticate through browser-based `aws login`; the renewable local session credentials expire, but the operator's access does not. MFA is required before any database metadata, secret, or Session Manager action is authorized. Operators cannot scale or redeploy the ECS service.

## Prerequisites

- AWS CLI authenticated through the `theokim-personal` profile.
- Session Manager plugin for the AWS CLI.
- `jq`, `lsof`, `nc`, and macOS `pbcopy` for password copying.
- The merged infrastructure configuration must have been applied so the ECS service has ECS Exec enabled, its task role has the four `ssmmessages` channel permissions, and the task definition contains the writable `rds-tunnel` sidecar.
- After the sidecar's first infrastructure apply, the backend deployment workflow must run once to combine the latest task-definition structure with the current immutable backend image and update the service.

Verify the local tools:

```bash
aws --version
session-manager-plugin --version
jq --version
aws sts get-caller-identity --profile theokim-personal
```

## Connect

From the infrastructure repository:

```bash
cd /Users/theokim/Documents/github/pharmacy_project/pharmacy_infrastructure

# Read-only readiness check; never prints the password.
./scripts/rds-tunnel.sh check

# Copy the current password to the macOS clipboard without printing it.
./scripts/rds-tunnel.sh password

# Open the tunnel in the foreground.
./scripts/rds-tunnel.sh start
```

Keep the tunnel terminal open. In a second terminal or a database GUI, connect to `127.0.0.1:35432`, database `pharmnote`, user `pharmnote_app`, with SSL mode `require`. For `psql`:

```bash
psql 'host=127.0.0.1 port=35432 dbname=pharmnote user=pharmnote_app sslmode=require'
```

Paste the clipboard password when prompted. Press Ctrl-C in the first terminal to close the tunnel.

### Session duration

The applied Session Manager preference allows each tunnel to remain open for at most six hours. AWS closes it when that maximum is reached, so reconnect for a later work period. The AWS idle ceiling is 60 minutes, and the foreground script opens a lightweight loopback database connection every ten minutes so a healthy tunnel does not expire merely because the SQL client is quiet. The helper stops automatically when the foreground session exits; it never retries or replaces a closed Session Manager session.

The six-hour ceiling becomes active only after the merged Terraform is applied. Updating an AWS login or role credential does not retroactively change an already established session, but a new tunnel still requires valid credentials. Run `./scripts/rds-tunnel.sh check` after apply, then open a new tunnel to use the new policy.

### When the backend is stopped

The script does not start billable compute unless explicitly requested. To start one task for the session and automatically restore desired count `0` when the tunnel closes:

```bash
./scripts/rds-tunnel.sh start --start-service
```

### When a pre-change task is still running

If the active task definition already contains `rds-tunnel` but the running task predates ECS Exec, replace it once, then open the tunnel:

```bash
./scripts/rds-tunnel.sh start --refresh-task
```

This performs an ECS rolling deployment. Use it only when the readiness check reports that no running tunnel sidecar has a ready ECS Exec agent. It cannot add a missing sidecar; apply the infrastructure and run the backend deployment first.

## GUI example

Use these values in DataGrip, DBeaver, TablePlus, or another PostgreSQL client:

- host: `127.0.0.1`
- port: `35432`
- database: `pharmnote`
- user: `pharmnote_app`
- password: run `./scripts/rds-tunnel.sh password`, then paste
- SSL: require encryption; hostname verification is not used because the client connects to loopback

Do not use the private RDS hostname as the GUI host. The GUI must connect to the local end of the Session Manager tunnel.

## Safety and troubleshooting

- Never commit the password, place it in shell history, or store it in a `.env` file. Retrieve it when needed from Secrets Manager.
- Local port `35432` is immutable for this project. If another process occupies it, stop that process; do not silently choose another project port. A one-off override is available as `--local-port`, but it does not change the registered project port.
- `ECS Exec is disabled`: merge and explicitly apply the infrastructure change before retrying.
- `No running RDS tunnel sidecar has a ready ECS Exec agent`: confirm the sidecar infrastructure was applied and the backend deployment completed; use `--refresh-task` only when the active task definition already contains the sidecar.
- `desired count is zero`: retry with `--start-service`; the script restores the prior count on exit.
- `TargetNotConnected`: confirm the task is healthy, its public-subnet HTTPS egress works, and its task role contains the four `ssmmessages` actions.
- `AccessDeniedException`: the selected AWS identity needs read-only RDS/ECS discovery, `secretsmanager:GetSecretValue`, Session Manager start/terminate permissions, and the ECS update permissions only when using `--start-service` or `--refresh-task`.
- A tunnel still closing near 20 idle minutes after this change indicates that the Session Manager preference has not been applied in the target account. Apply the reviewed infrastructure plan and open a new session; existing sessions do not adopt preference changes.

## Owner: bootstrap a new operator login

Terraform owns the IAM user, group membership, and policies. It intentionally does not own a console password, because putting a login profile in Terraform would place password material in Terraform state. After the IAM change is merged and applied, create the one-time login profile without printing the password:

```bash
operator_username='pharmnote-prototype-rds-tunnel-taechantnc'
one_time_password="$(openssl rand -base64 32)"

aws iam create-login-profile \
  --profile theokim-personal \
  --user-name "$operator_username" \
  --password "$one_time_password" \
  --password-reset-required >/dev/null

printf '%s' "$one_time_password" | pbcopy
unset one_time_password
```

Send the console URL, IAM username, and clipboard password through a private channel. The operator must change it and enroll MFA immediately. Never create an IAM access key for this user.

The tunnel creates no database ingress rule. Session Manager traffic is authenticated through AWS IAM and CloudTrail records the control-plane session activity. Database authorization still uses the current RDS username and password.
