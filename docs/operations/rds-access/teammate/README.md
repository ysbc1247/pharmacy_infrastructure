# Teammate setup: connect to the private PharmNote database

This is the complete first-time setup for GitHub user `taechantnc`. The database remains private; your Mac connects through an MFA-authenticated AWS Session Manager tunnel.

Your IAM identity and tunnel permission are ongoing, not a one-time grant. You can connect whenever you need to until the repository owner deliberately removes your access. Only the locally cached AWS login session expires; sign in again to renew it.

## What you receive from the repository owner

Ask the owner for these three values through a private channel:

- AWS console URL: `https://876340401311.signin.aws.amazon.com/console`
- IAM username: `pharmnote-prototype-rds-tunnel-taechantnc`
- one-time AWS console password

The one-time password must be changed at first sign-in. You do not receive an AWS access key.

## 1. Accept and clone the GitHub repository

Accept the invitation to `ysbc1247/pharmacy_infrastructure`, then run:

```bash
gh auth login
gh repo clone ysbc1247/pharmacy_infrastructure
cd pharmacy_infrastructure
```

## 2. Install the Mac tools

```bash
brew install awscli jq
brew install --cask session-manager-plugin
```

Confirm that AWS CLI is version `2.32.0` or newer:

```bash
aws --version
session-manager-plugin --version
jq --version
```

macOS already provides `lsof` and `pbcopy`, which the tunnel script uses.

## 3. Finish the one-time AWS account setup

1. Open `https://876340401311.signin.aws.amazon.com/console`.
2. Sign in with IAM username `pharmnote-prototype-rds-tunnel-taechantnc` and the one-time password from the owner.
3. Set a new unique password when prompted.
4. Open your IAM user menu, choose **Security credentials**, then **Assign MFA device**.
5. Register an authenticator app and confirm that the MFA device is enabled.

Database discovery, password retrieval, and tunnel sessions are denied until MFA is present.

## 4. Authenticate this local work session

```bash
aws login --profile pharmnote-tunnel --region ap-northeast-2
```

Complete the browser sign-in with the same IAM username, password, and MFA code. AWS stores renewable session credentials—not a permanent access key—and refreshes them for up to 12 hours. When that session expires, run the same `aws login` command again. Your IAM user and tunnel permission remain active.

Verify the identity:

```bash
aws sts get-caller-identity --profile pharmnote-tunnel
```

The account in the output must be `876340401311` and the ARN must end with `user/pharmnote/prototype/operators/pharmnote-prototype-rds-tunnel-taechantnc`.

## 5. Check access and copy the database password

From the repository root:

```bash
./scripts/rds-tunnel.sh check --profile pharmnote-tunnel
./scripts/rds-tunnel.sh password --profile pharmnote-tunnel
```

The second command copies the current password to the Mac clipboard without printing it.

## 6. Open the tunnel

```bash
./scripts/rds-tunnel.sh start --profile pharmnote-tunnel
```

Keep that terminal open. Press `Ctrl-C` there when you are finished.

In DataGrip, DBeaver, TablePlus, or another PostgreSQL client, enter:

| Field | Value |
| --- | --- |
| Host | `127.0.0.1` |
| Port | `35432` |
| Database | `pharmnote` |
| Username | `pharmnote_app` |
| Password | Paste from the clipboard |
| SSL mode | `require` |

For `psql` in a second terminal:

```bash
psql 'host=127.0.0.1 port=35432 dbname=pharmnote user=pharmnote_app sslmode=require'
```

## 7. Disconnect

Press `Ctrl-C` in the tunnel terminal, then remove the cached AWS login session:

```bash
aws logout --profile pharmnote-tunnel
```

## Troubleshooting

- `aws: error: argument command: Invalid choice 'login'`: upgrade AWS CLI to version `2.32.0` or newer.
- `AccessDeniedException` before MFA setup: finish step 3, then run `aws logout --profile pharmnote-tunnel` and log in again.
- `ExpiredToken`: run `aws login --profile pharmnote-tunnel --region ap-northeast-2` again.
- `TargetNotConnected`: send the full error to the repository owner; do not use `--refresh-task`.
- `desired count is zero`: ask the owner to start the backend; your identity intentionally cannot scale or redeploy ECS.
- Port `35432` is in use: close the other tunnel or database-forwarding process. Do not choose another project port.

Never paste the database password into chat, a ticket, source code, `.env`, or shell history. Retrieve it again with the checked-in command when needed.
