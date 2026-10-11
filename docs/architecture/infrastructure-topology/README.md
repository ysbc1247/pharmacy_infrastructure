# PharmNote infrastructure topology

## Current decision — main only, 2026-10-11

UAT is retired: remove its API route, stage, domain mapping, process, gateway, mounts and main-role grants; block lifecycle actions and keep standalone desired count zero. Preserve the existing stored generations and static web branch. Main alone keeps 512 CPU units/2048 MiB, a 1792 MiB container with the existing 224 MiB heap, and one public IPv4. [Deployment and verification](../../implementations/uat-retirement/README.md) distinguish the approved topology from live evidence. The shared-task and standalone-UAT sections below are historical.

```mermaid
flowchart LR
    M["Main API"] --> V["Existing VPC Link / ECS Cloud Map"]
    V --> A["Main JVM :8080 — 1792 MiB container"]
    subgraph T["One main-only Fargate task: 0.5 vCPU / 2 GiB / one IPv4"]
        A
        R["RDS tunnel — 16 MiB reservation"]
    end
    A --> D["Existing RDS / main database"]
    A --> F["Existing EFS / main mount"]
    U["UAT API: no stage or domain mapping"]
```

## Shared-task variant — updated 2026-10-11

Historical verification at 2026-10-10 19:11 KST: shared mode and routing are applied, both APIs are healthy, and one 512-CPU-unit/1024-MiB task with one public IPv4 is running. The standalone UAT service remains stopped. See [deployment evidence](../../implementations/uat-shared-task/README.md#live-verification--2026-10-10-1911-kst).

With `uat_shared_task_enabled=true`, the runtime below replaces the standalone-UAT variant in the historical diagrams. Both APIs keep their domains/CORS and the shared VPC Link; ECS manages one Cloud Map registration. Main/UAT share task IAM, network and restarts, while process credentials, databases and file mounts remain separate. The legacy UAT service stays at zero. Approved capacity is 512 CPU units/2048 MiB with one public IP; main/UAT hard limits are 960/896 MiB and heap caps remain 224/128 MiB. The 2026-10-11 memory increase follows a UAT OOM that restarted both applications. Routing is enabled only after the shared runtime passes readiness. See the [rollout contract](../../implementations/uat-shared-task/README.md).

```mermaid
flowchart LR
    M["Main API: fixed main selector"] --> V["Existing VPC Link / ECS Cloud Map"]
    U["UAT API: fixed uat selector"] --> V
    subgraph T["One Fargate task: 0.5 vCPU / 2 GiB / one IPv4"]
        G["Gateway :8080"] --> A["Main JVM 127.0.0.1:8081"]
        G --> B["UAT JVM 127.0.0.1:8082"]
    end
    V --> G
    A --> D["Existing RDS / separate logical databases"]
    B --> D
    A --> F["Existing EFS / separate mounts"]
    B --> F
```

[한국어](README.ko.md)

Status: source-backed documentation of the committed prototype architecture as of 2026-09-29.

This document is the complete visual map of the Terraform in `bootstrap/` and `environments/prototype/`. It describes configured architecture, not proof that the resources are currently deployed. The [platform decision](../prototype-platform/README.md) explains why these services were selected, the [deployment runbook](../../implementations/prototype-deployment/README.md) explains how to operate them, and the [cost ledger](../../operations/infrastructure-costs/README.md) records their prices.

## Scope and reading rules

- Solid arrows show synchronous request, control, or data paths.
- Dotted arrows show optional, external, lifecycle, or placement relationships.
- A cylinder is durable or metered storage; a rectangle is a managed service, process, or boundary.
- `pharm-note.com` is the configured root, with the web app at both the apex and `dapharm.pharm-note.com`. DNS/TLS nodes disappear only when `domain_name` is explicitly set to empty for the AWS-managed endpoint fallback.
- Terraform initially creates the ECS service with desired count `0`; the backend deployment workflow later raises it to `1` and owns task-definition and count changes.
- Cloud Map participates in target discovery and registration. It is not a data proxy between the VPC Link and the ECS task.

## 1. Runtime and data flow

```mermaid
flowchart LR
    subgraph client ["Clients"]
        browser["Web browser"]
        mobile["Expo mobile app"]
        operator["Authorized local DB operator"]
    end

    subgraph gateway ["Public delivery"]
        amplify["Amplify Hosting"]
        apiGateway["API Gateway HTTP API"]
    end

    subgraph service ["Private application path"]
        vpcLink["API Gateway VPC Link"]
        cloudMap["Cloud Map discovery"]
        ecsBackend["ECS Fargate backend"]
        rdsTunnel["Writable RDS tunnel sidecar"]
    end

    subgraph datastore ["State and telemetry"]
        postgres[("RDS PostgreSQL")]
        signatures[("EFS private signatures")]
        secrets["Secrets Manager"]
        backendLogs[("CloudWatch backend logs")]
        apiLogs[("CloudWatch API logs")]
    end

    subgraph external ["External lifecycle and dependencies"]
        backups["AWS Backup"]
        dependencies["AWS APIs and HTTPS dependencies"]
        ses["Amazon SES invitation delivery"]
        recipient["Invited user mailbox"]
        sessionManager["Systems Manager port forwarding"]
    end

    browser -->|"Loads SPA"| amplify
    browser -->|"HTTPS API"| apiGateway
    mobile -->|"HTTPS API"| apiGateway
    operator -->|"IAM-authenticated session"| sessionManager
    sessionManager -->|"ECS Exec tunnel"| rdsTunnel
    apiGateway -->|"HTTP proxy"| vpcLink
    vpcLink -->|"Discovers targets"| cloudMap
    cloudMap -->|"Registers SRV target"| ecsBackend
    ecsBackend -->|"SQL 5432"| postgres
    rdsTunnel -->|"SQL 5432"| postgres
    ecsBackend -->|"NFS 2049"| signatures
    ecsBackend -->|"Reads at startup"| secrets
    ecsBackend -->|"Writes logs"| backendLogs
    apiGateway -->|"Writes access logs"| apiLogs
    signatures -.->|"Automatic backups"| backups
    ecsBackend -.->|"HTTPS egress"| dependencies
    ecsBackend -.->|"Default SES: task-role send"| ses
    ses -.->|"Authenticated invitation"| recipient

    style client fill:#C2E5FF,stroke:#3DADFF
    style gateway fill:#DCCCFF,stroke:#874FFF
    style service fill:#FFE0C2,stroke:#FF9E42
    style datastore fill:#CDF4D3,stroke:#66D575
    style external fill:#D9D9D9,stroke:#B3B3B3
```

The browser receives the static Vite SPA from Amplify. Extensionless client-side routes are rewritten to `/index.html` with HTTP 200 while static asset extensions are excluded, so direct React Router navigation succeeds without masking a missing asset. The browser and native app then call the same API base URL. API Gateway exposes the only public backend ingress. Its `$default` route uses an HTTP proxy integration over the VPC Link and the Cloud Map service ARN. ECS registers and deregisters task IP/port targets in the `pharmnote-prototype.internal` private namespace.

The Spring Boot container runs on port `8080`, reads PostgreSQL over `5432`, mounts the encrypted EFS access point at `/var/lib/pharmnote/private-data` over `2049`, reads four values from one Secrets Manager secret through the execution role, and writes application logs with the `awslogs` driver. API Gateway writes structured access logs separately. Both log groups retain data for 14 days.

With the default SES provider and custom domain enabled, the backend sends activation invitations through the Terraform-managed SES domain identity. Its task role can call only `ses:SendEmail` on that exact sender identity and, while the account is sandboxed, exact verified-recipient identity ARNs. The policy also constrains the sender and recipients; no wildcard SES resource is used. Terraform injects the verified sender address, while the same-account application request deliberately omits delegation-only SES v2 `FromEmailAddressIdentityArn`. The sender is `invite@pharm-note.com`, and the activation link targets the Dapharm company hostname. SES delivery is outbound only; recipient mailbox hosting and inbound mail remain external.

Authorized local database clients use `scripts/rds-tunnel.sh` to open an IAM-authenticated Systems Manager session to the task's non-essential `rds-tunnel` sidecar. ECS Exec requires a writable container root filesystem, so the application backend remains read-only while the digest-pinned sidecar is writable and carries no application secrets or persistent mounts. Both containers share the task ENI and security group, allowing the sidecar to reach the private RDS endpoint over the existing TCP `5432` rule. The local client sees only `127.0.0.1:35432`; the password is read on demand from Secrets Manager and is never committed or printed by the tunnel workflow.

The prototype and isolated UAT task definitions explicitly enable the passwordless demonstration-admin shortcut. The application remains responsible for its fixed `demo` tenant and `admin` identity, exact frontend-origin check, active/unlocked account, per-IP rate limit, and security audit. UAT additionally requires the administrator UUID in the current generation tester allowlist and issues only UAT credentials. This public demonstration entry point does not authenticate the caller; the application default remains disabled, and the exception must not extend to another production environment. No network, database, file, capacity, or scheduled-shutdown boundary changes.

## 2. VPC, subnet, route, and security boundaries

```mermaid
flowchart LR
    internetClient["Internet clients"]
    localOperator["Authorized local operator"]
    publicApi["Regional API Gateway"]
    awsEndpoints["AWS APIs and HTTPS dependencies"]
    sessionManager["Systems Manager"]

    subgraph vpc ["VPC 10.42.0.0/16 in two availability zones"]
        internetGateway["Internet Gateway"]
        resolver["VPC DNS resolver"]

        subgraph publicTier ["Public tier"]
            publicSubnets["Two public subnets"]
            publicRoute["Default route to IGW"]
            ecsTasks["Fargate task: read-only backend plus writable tunnel sidecar"]
        end

        subgraph privateTier ["Isolated private tier"]
            privateSubnets["Two private subnets"]
            privateRoute["No default route"]
            linkEnis["VPC Link ENIs"]
            rdsInstance[("Single-AZ RDS in DB subnet group")]
            efsTargets[("EFS mount target per AZ")]
        end
    end

    internetClient -->|"HTTPS"| publicApi
    localOperator -->|"IAM session"| sessionManager
    sessionManager -->|"ECS Exec data channels"| ecsTasks
    publicApi -->|"Private integration"| linkEnis
    linkEnis -->|"SG 8080"| ecsTasks
    ecsTasks -->|"SG 5432"| rdsInstance
    ecsTasks -->|"SG 2049"| efsTargets
    ecsTasks -->|"TCP and UDP 53"| resolver
    ecsTasks -->|"HTTPS 443"| internetGateway
    internetGateway -->|"Internet egress"| awsEndpoints
    publicSubnets --- publicRoute
    publicRoute --> internetGateway
    publicSubnets -.->|"Task placement"| ecsTasks
    privateSubnets --- privateRoute
    privateSubnets -.->|"Hosts ENIs"| linkEnis
    privateSubnets -.->|"Subnet group"| rdsInstance
    privateSubnets -.->|"Mount targets"| efsTargets

    style vpc fill:#F5F5F5,stroke:#B3B3B3
    style publicTier fill:#FFECBD,stroke:#FFC943
    style privateTier fill:#CDF4D3,stroke:#66D575
```

The two public and two private subnet CIDRs are derived from the VPC CIDR and the first two available AZs. Public subnets map public IPs and share a route table with `0.0.0.0/0` through the internet gateway. Private subnets share a route table with no default route. There is no NAT Gateway and no interface VPC endpoint.

Fargate uses public subnets and a public IP only for outbound HTTPS. A public IP does not make port `8080` publicly reachable because the backend security group accepts it only from the VPC Link security group. RDS remains non-public and Single-AZ, although its subnet group spans both private subnets. EFS has one private mount target per AZ.

ECS Exec uses the tunnel sidecar's existing outbound HTTPS path to Systems Manager; it adds no inbound security-group rule. Port-forwarded PostgreSQL traffic originates inside the shared Fargate task network boundary and reaches RDS through the same TCP `5432` rule as the application. No direct Internet-to-RDS path exists.

### Security-group contract

| Source | Destination | Protocol/port | Rule |
| --- | --- | --- | --- |
| API Gateway VPC Link SG | Backend SG | TCP `8080` | Only backend ingress |
| Backend SG | Database SG | TCP `5432` | PostgreSQL only |
| Backend SG | EFS SG | TCP `2049` | NFS only |
| Backend SG | VPC CIDR | TCP/UDP `53` | VPC DNS and Cloud Map resolution |
| Backend SG | `0.0.0.0/0` through IGW | TCP `443` | AWS APIs, image/runtime dependencies, and approved HTTPS egress |
| Internet | Database SG or EFS SG | Any | No rule; blocked |

Security groups are stateful, so response traffic is permitted without reverse ingress rules. The database and EFS groups declare no general egress because they do not initiate application connections.

## 3. Bootstrap, identity, and deployment control plane

```mermaid
flowchart LR
    subgraph actors ["Operators and GitHub workflows"]
        operator["Authorized operator"]
        dbOperator["Invited database operator"]
        infraActions["Infrastructure Actions<br/>Repository-scoped self-hosted macOS runner"]
        backendActions["Backend Actions"]
        frontendActions["Frontend Actions"]
        mobileActions["Mobile Actions"]
    end

    subgraph bootstrap ["One-time bootstrap"]
        bootstrapApply["Bootstrap Terraform"]
        oidc["GitHub OIDC provider"]
        terraformRole["Terraform GitHub role"]
    end

    subgraph state ["Remote state"]
        stateBucket[("Versioned S3 state")]
        stateKey["Rotating KMS key"]
        stateLock["Native S3 lockfile"]
    end

    subgraph deploy ["Deployment and human access identities"]
        backendRole["Backend deploy role"]
        frontendRole["Frontend deploy role"]
        tunnelUser["Dedicated tunnel IAM user"]
        tunnelGroup["MFA-gated tunnel operator group"]
        localLogin["AWS login temporary credentials"]
    end

    subgraph targets ["Deployment targets"]
        prototype["Prototype Terraform resources"]
        ecr[("Immutable ECR images")]
        ecsService["ECS service and task definition"]
        amplifyApp["Amplify app and main branch"]
        tunnelTarget["One DB secret and approved tunnel session"]
    end

    subgraph externalDelivery ["External mobile delivery"]
        expoEas["Expo EAS Build Update Submit"]
    end

    operator -->|"Explicit apply"| bootstrapApply
    dbOperator -->|"Password and MFA"| localLogin
    tunnelUser -->|"Authorizes"| localLogin
    tunnelUser -->|"Member"| tunnelGroup
    localLogin -->|"Temporary credentials"| tunnelGroup
    bootstrapApply --> stateBucket
    bootstrapApply --> stateKey
    bootstrapApply --> oidc
    bootstrapApply --> terraformRole
    stateKey -->|"Encrypts"| stateBucket
    stateBucket --- stateLock
    infraActions -->|"OIDC token"| oidc
    backendActions -->|"OIDC token"| oidc
    frontendActions -->|"OIDC token"| oidc
    mobileActions -.->|"Build update submit"| expoEas
    oidc -->|"Exact subjects"| terraformRole
    oidc -->|"Exact subjects"| backendRole
    oidc -->|"Exact subjects"| frontendRole
    terraformRole -->|"Plan and apply"| prototype
    terraformRole -->|"State and lock"| stateBucket
    terraformRole -->|"Scoped user lifecycle"| tunnelUser
    terraformRole -->|"Scoped group lifecycle"| tunnelGroup
    backendRole -->|"Push and scan"| ecr
    backendRole -->|"Register and update"| ecsService
    frontendRole -->|"Manual artifact deploy"| amplifyApp
    tunnelGroup -->|"Read and start session"| tunnelTarget
    prototype -.->|"Exports API URL"| expoEas

    style actors fill:#C2E5FF,stroke:#3DADFF
    style bootstrap fill:#FFECBD,stroke:#FFC943
    style state fill:#CDF4D3,stroke:#66D575
    style deploy fill:#DCCCFF,stroke:#874FFF
    style targets fill:#FFE0C2,stroke:#FF9E42
    style externalDelivery fill:#D9D9D9,stroke:#B3B3B3
```

Bootstrap creates or reuses the account-wide GitHub OIDC provider, then creates the encrypted state bucket, KMS key/alias, and infrastructure role. The role may manage only the exact prototype tunnel operator group and dedicated operator user path/name prefix; this includes Terraform's group policy, managed-policy attachment, membership, and user lifecycle, but excludes access-key creation and account-wide user/group management. The main environment uses the S3 backend key `prototype/terraform.tfstate` with native S3 locking; DynamoDB locking is intentionally absent.

The infrastructure repository runs CI, security, manual plan, and manual apply jobs on its repository-scoped `pharmnote-infrastructure-mac` self-hosted macOS ARM64 runner, with no GitHub-hosted fallback. Plan and apply use short-lived OIDC credentials. Apply additionally requires the exact text `APPLY` and the `prototype-apply` GitHub environment. The backend and frontend repositories use different roles with exact legacy and immutable GitHub subject claims:

- the backend role may publish and inspect the one ECR repository, register task definitions, update the one ECS service, and pass only the execution and task roles;
- the frontend role may create/start Amplify deployments and read jobs only for the app, `main` branch, deployments, and jobs;
- the ECS execution role pulls the image, writes logs, and reads the one secret;
- the ECS task role may mount and write only through the configured EFS access point and open the four required `ssmmessages` control/data channels used by the tunnel sidecar's ECS Exec agent.

Human database operators are separate from deployment identities. Terraform creates one persistent, dedicated IAM user per approved GitHub username and places it in the tunnel operator group; that access remains until the operator is deliberately removed from Terraform. The user changes a one-time console password, enrolls MFA, and uses AWS CLI `aws login` to receive renewable local session credentials. An expired login session is reauthenticated without reprovisioning the operator. The MFA-gated group can discover the one prototype service and RDS instance, read the one database secret, and start or terminate only its own `AWS-StartPortForwardingSessionToRemoteHost` sessions. It has no access key, ECS update, ECS interactive shell, deployment, or Terraform permission.

Native mobile delivery remains outside Terraform and AWS deployment IAM. The mobile repository uses Expo EAS for builds, runtime-compatible updates, and store submission, and consumes the same `mobile_api_base_url` output as the web client.

No workflow or human operator stores a long-lived AWS access key. Terraform outputs supply repository workflows with role ARNs, repository/app/cluster identifiers, public URLs, and the generated tunnel operator IAM usernames.

## 4. Route 53 and ACM domain path

```mermaid
flowchart LR
    start(["Evaluate domain inputs"])
    domainDisabled{"domain_name explicitly empty?"}
    managedEndpoints["Use Amplify and API Gateway endpoints"]
    route53Registration["Route 53 Domains registers pharm-note.com and creates zone"]
    zoneProvided{"route53_zone_id set?"}
    reuseZone["Reuse existing public zone"]
    createZone["Create protected public zone for an external-domain override"]
    delegate["Delegate at that external registrar"]
    zoneReady["Hosted zone ready"]
    frontendCert["Request pharm-note.com certificate with dapharm SAN in us-east-1"]
    apiCert["Request api.pharm-note.com certificate in Seoul"]
    frontendValidation["Create apex and dapharm validation records"]
    apiValidation["Create API validation record"]
    amplifyDomain["Associate apex and dapharm with Amplify main"]
    apiDomain["Create Regional API custom domain"]
    apiAliases["Create A and AAAA aliases"]
    emailIdentity["Create SES domain identity with 2048-bit Easy DKIM"]
    mailDns["Publish DKIM, bounce MAIL FROM MX/SPF, and DMARC records"]
    customEndpoints["Publish web, API, and authenticated invitation sender"]

    start --> domainDisabled
    domainDisabled -->|"Yes"| managedEndpoints
    domainDisabled -->|"No; pharm-note.com default"| zoneProvided
    route53Registration -.->|"Supplies zone ID"| reuseZone
    zoneProvided -->|"Yes"| reuseZone
    zoneProvided -->|"No"| createZone
    createZone --> delegate
    delegate --> zoneReady
    reuseZone --> zoneReady
    zoneReady --> emailIdentity
    emailIdentity --> mailDns
    mailDns --> customEndpoints
    zoneReady --> frontendCert
    zoneReady --> apiCert
    frontendCert --> frontendValidation
    frontendValidation --> amplifyDomain
    apiCert --> apiValidation
    apiValidation --> apiDomain
    apiDomain --> apiAliases
    amplifyDomain --> customEndpoints
    apiAliases --> customEndpoints

    style domainDisabled fill:#FFECBD,stroke:#FFC943
    style zoneProvided fill:#FFECBD,stroke:#FFC943
    style managedEndpoints fill:#CDF4D3,stroke:#66D575
    style customEndpoints fill:#CDF4D3,stroke:#66D575
```

The default configuration prepares `pharm-note.com`; the explicit empty-domain fallback is the only path that creates no public hosted zone, certificate, custom endpoint, SES identity, mail DNS, or SES task-role permission. Route 53 Domains creates and delegates a hosted zone automatically during the explicit registration purchase. The final Terraform plan must receive that `route53_zone_id` and reuse it. Creating a protected zone and delegating it manually remains supported only for an externally registered domain override; the pre-registration `pharm-note.com` review plan must not be applied because it would create a duplicate zone.

Amplify requires a `us-east-1` certificate for the `pharm-note.com` apex with `dapharm.pharm-note.com` as a subject alternative name; the `api.pharm-note.com` Regional API Gateway certificate belongs in `ap-northeast-2`. Both are DNS-validated, non-exportable public ACM certificates. The Amplify association maps both the empty apex prefix and `dapharm` to the existing `main` branch. API Gateway uses TLS 1.2, a `$default` stage mapping, and dual-stack Route 53 A/AAAA aliases. The managed Amplify origin, apex, and Dapharm company origin remain allowed by both CORS layers, and the original API Gateway endpoint remains enabled for mobile compatibility and rollback.

SES uses a `pharm-note.com` domain identity with 2048-bit Easy DKIM. Route 53 publishes the three generated DKIM CNAME records, `bounce.pharm-note.com` MX/SPF records for the custom MAIL FROM domain, and `_dmarc.pharm-note.com` with monitoring policy `p=none`. MX failure rejects the message instead of falling back to the default SES MAIL FROM domain. While the account remains sandboxed, both protected GitHub environments provide the same JSON list of verified recipients; Terraform adds only those recipient identity ARNs and restricts `ses:Recipients`. The list returns to empty after production access is live. These records authenticate outbound invitation delivery; they do not create a mailbox.

## Optional SMTP invitation path — 2026-09-29

SES remains the default. Selecting SMTP retains the SES identity/DNS and, by default, the exact SES send grant during transition. The existing service stays on its deployed revision until the backend workflow renders the reviewed immutable image into the latest configured family revision and updates the service. Terraform registration alone does not cut over, and its `:bootstrap` image must never be run directly. Only an explicit post-acceptance `invitation_ses_send_enabled=false` removes the old grant; restore it before SES rollback.

```mermaid
flowchart LR
    owner["Mailbox owner: private credential provisioning"]
    smtpParams[("Two Standard SecureStrings: main/invitation-smtp")]
    execution["Main ECS execution role: exact GetParameters"]
    mainApp["Main backend: credential snapshot at task start"]
    smtpProvider["External authenticated SMTP provider"]
    smtpRecipient["Approved recipient mailbox"]
    owner -.->|"Outside Terraform; default aws/ssm key"| smtpParams
    smtpParams -->|"Two exact ARNs only"| execution
    execution -->|"ECS secrets injection"| mainApp
    mainApp -.->|"Selected TLS port: STARTTLS 587 or implicit 465"| smtpProvider
    smtpProvider -.->|"Invitation delivery"| smtpRecipient
```

This opt-in path creates no mailbox or credential values in Terraform. Main egress permits only the selected SMTP port to public IPv4; backend certificate/hostname validation secures the configured provider. The exact paths are outside the UAT-operator-readable `/main/runtime/` prefix. UAT receives no credentials or SMTP egress and stays unconfigured; empty-domain mode rejects SMTP. Two secret values are supplied outside Terraform as Standard SecureStrings using the existing AWS-managed SSM key; no customer-managed key or Secrets Manager resource is added. The main execution-role grant precedes task-template registration. See the [SMTP operations guide](../../operations/invitation-smtp/README.md) for configuration, permission/cutover order and evidence boundaries.

## Terraform resource inventory

| Layer | Terraform-managed resources | Placement or lifecycle |
| --- | --- | --- |
| Bootstrap state | S3 bucket, versioning, KMS encryption and alias, public-access block, TLS-only bucket policy | Separate bootstrap; bucket and key protected from destroy |
| Bootstrap identity | Optional GitHub OIDC provider, Terraform GitHub role and policies | Reuses an existing account provider when supplied |
| Network | VPC, internet gateway, two public subnets, two private subnets, public/private route tables and associations | `ap-northeast-2`, first two available AZs |
| Edge API | HTTP API, `$default` route/stage, HTTP proxy integration, VPC Link, API log group | Public API to private integration; 50 requests/second rate and 100 burst |
| Web | Amplify app and `main` branch at the apex and `dapharm.pharm-note.com` | Static manual artifact deployment; auto-build disabled |
| Compute | ECS cluster, 0.5-vCPU/1-GiB task definition with a read-only backend and writable non-essential tunnel sidecar, ECS-Exec-enabled Fargate service, backend log group | Both containers share one task allocation; desired count starts at `0`; deployment owns later count and revisions |
| Discovery | Cloud Map private DNS namespace and SRV service | ECS owns instance registration and deregistration |
| Images | Immutable ECR repository and lifecycle policy | Scan on push; retain most recent 20 images |
| Relational data | DB subnet group and encrypted RDS PostgreSQL | Private, Single-AZ, 20 GiB gp3, autoscaling ceiling 50 GiB, seven-day backups |
| Private files | Encrypted EFS, two mount targets, access point, automatic backup policy | General Purpose/bursting; Standard-IA transition after 30 days |
| Secrets | Generated DB password, JWT secret, signature key, one Secrets Manager secret/version | Secret values remain sensitive Terraform state |
| Runtime identity | ECS execution role/policy and ECS task role/policy | Secret read through execution role; EFS, the tunnel sidecar's four ECS Exec message-channel actions, and sender/temporary sandbox-recipient exact-identity `ses:SendEmail` through task role |
| Human database identity | Persistent dedicated tunnel IAM users, operator group, MFA-gated inline policies, `SignInLocalDevelopmentAccess` attachment | Renewable browser-authenticated local sessions; one secret and approved port-forwarding sessions only; console login profiles remain outside Terraform state |
| Deployment identity | Repository-scoped infrastructure, backend, and frontend OIDC roles/policies | No static AWS credentials; infrastructure IAM management is scoped to PharmNote roles/policies plus the exact tunnel operator group and dedicated user prefix |
| External mobile delivery | Expo EAS Build, Update, and Submit | Outside Terraform; consumes `mobile_api_base_url` |
| Public DNS/TLS | Route 53 registration-created `pharm-note.com` zone reused by ID, two ACM certificates and validations, apex plus `dapharm.pharm-note.com` Amplify associations, `api.pharm-note.com` custom domain/mapping, A/AAAA aliases | Configured by default; company hostname may be disabled with an explicit empty `tenant_frontend_subdomain`; all custom resources are omitted by the empty-domain fallback |
| Invitation email | SES v2 domain identity, Easy DKIM, custom MAIL FROM, three DKIM CNAME records, MAIL FROM MX/SPF, DMARC, ECS sender configuration, and temporary verified-recipient sandbox allowlist | Outbound invitations from `invite@pharm-note.com`; all resources and runtime values are omitted by the empty-domain fallback |
| Optional SMTP invitations | Conditional main execution-role exact-parameter policy, selected-port egress, ECS SMTP configuration and two secret ARN references | External mailbox/provider and operator-created Standard SecureStrings; no Terraform credential values; SES grant retained until explicit post-cutover retirement; absent for UAT/no-domain |

## Explicitly absent from the architecture

The diagrams intentionally do not show components that Terraform does not create:

- no NAT Gateway, ALB/NLB, interface VPC endpoints, bastion host, or public RDS endpoint;
- no Kubernetes/EKS, Redis/ElastiCache, queue, event bus, Lambda, WAF, or multi-region failover;
- no second always-on ECS task, RDS Multi-AZ standby, or read replica;
- no S3 bucket for private signatures; EFS is the persistence boundary;
- no DynamoDB state lock table; the S3 backend lockfile is authoritative;
- no Route 53 registrar resource; `.kr` renewal and registrar delegation are operator actions outside AWS;
- no mailbox hosting, inbound SES receipt rules, Mail Manager, dedicated IP, Virtual Deliverability Manager, or campaign delivery service;
- no automatic Terraform apply from pull requests and no long-lived AWS access keys.

If one of these components is introduced, update both topology documents, the platform decision, the cost ledger, and the affected runbook in the same change.

## Source map and maintenance contract

| Concern | Source of truth |
| --- | --- |
| Bootstrap, state, and infrastructure role | [`bootstrap/`](../../../bootstrap/) |
| Network and security-group rules | [`network.tf`](../../../environments/prototype/network.tf), [`security.tf`](../../../environments/prototype/security.tf) |
| API and discovery path | [`api_gateway.tf`](../../../environments/prototype/api_gateway.tf), [`service_discovery.tf`](../../../environments/prototype/service_discovery.tf) |
| ECS runtime and IAM | [`ecs.tf`](../../../environments/prototype/ecs.tf), [`ecs_iam.tf`](../../../environments/prototype/ecs_iam.tf) |
| RDS, EFS, secrets, ECR, and Amplify | [`database.tf`](../../../environments/prototype/database.tf), [`storage.tf`](../../../environments/prototype/storage.tf), [`secrets.tf`](../../../environments/prototype/secrets.tf), [`ecr.tf`](../../../environments/prototype/ecr.tf), [`amplify.tf`](../../../environments/prototype/amplify.tf) |
| Public domains and certificates | [`domains.tf`](../../../environments/prototype/domains.tf) |
| Invitation identity, authentication DNS, and send permission | [`email.tf`](../../../environments/prototype/email.tf), [`invitation_smtp.tf`](../../../environments/prototype/invitation_smtp.tf), [`ecs.tf`](../../../environments/prototype/ecs.tf) |
| Deployment roles and exported contracts | [`deployment_iam.tf`](../../../environments/prototype/deployment_iam.tf), [`outputs.tf`](../../../environments/prototype/outputs.tf) |
| Private RDS operator access | [`scripts/rds-tunnel.sh`](../../../scripts/rds-tunnel.sh), [RDS access runbook](../../operations/rds-access/README.md) |
| Plan, apply, lint, and security gates | [`.github/workflows/`](../../../.github/workflows/) |

Every architecture change must update Mermaid nodes and edges from source, keep this file synchronized with [the Korean version](README.ko.md), and distinguish current, optional, runtime-owned, and explicitly absent components. Do not add a node merely because an AWS service is mentioned in prose; it must be created, called, or required by the committed configuration.

## Optional UAT boundary

```mermaid
flowchart LR
  workflow["Protected infrastructure workflow"] --> operator["One-off UAT operator"]
  workflow --> recovery["One-time main recovery"]
  registry["Operator ECR / five versions"] --> operator
  operator --> mainDb["Main database / fenced read"]
  operator --> candidate["Candidate and active UAT databases"]
  operator --> mainFiles["Main EFS access point / read only"]
  operator --> uatFiles["UAT generation access point / read-write"]
  operator --> evidence["Existing S3 and KMS / aggregate evidence"]
  operator --> parameters["Standard SSM / runtime and generation credentials"]
  operator --> capacity["RDS CloudWatch capacity metrics"]
  operator --> stop["One-time UAT stop"]
  operator --> uatService["UAT ECS service / zero or one task"]
  stop --> uatService
  recovery --> mainService["Main ECS service"]
  migration["One-off main migration / shared database lock"] --> mainDb
```

The one-off operator in `uat_operator.tf` uses a separate immutable ECR repository retaining five versions, the existing backend secret for maintenance, generation-scoped Standard SSM parameters, and aggregate verification manifests under `prototype/uat/` in the existing encrypted state bucket. It shares the UAT network/security group; main EFS is mounted read-only and the candidate access point read-write. The filesystem policy denies unrelated/anonymous principals, unencrypted access, main/UAT cross-access-point mounts, and operator writes outside its candidate. The operator reads RDS CloudWatch capacity metrics before clone/start. `uat_main_migration.tf` adds a separate bounded owner-credential task with no application AWS permissions. All application containers use runtime credentials after staged main enforcement. No standing operator service is created.

The protected infrastructure workflow owns clone, promote, rollback, start and stop. Backend UAT delivery can publish only images; frontend UAT delivery can publish only the Amplify `uat` branch. Main migrations and all UAT operations share one PostgreSQL advisory lock. The independent main recovery role can restore only main desired count; the independent stop role can stop only UAT. These roles are deliberately separate. Bootstrap may enable UAT declarations before main role enforcement, but startup checks the actual main deployment and refuses an owner-credential runtime.

The conditional `uat.tf`, `uat_domains.tf`, and `uat_deployment_iam.tf` add `uat.pharm-note.com` on Amplify branch `uat` and `uat-api.pharm-note.com` on an independent HTTP API. That API shares the existing VPC Link and reaches only `backend-uat` in the existing ECS cluster/private namespace. The separate 0.5 vCPU/1 GiB service starts at zero tasks. Its PostgreSQL database is `pharmnote_uat` on the same RDS host/5432. Its EFS access point uses `/uat/<clone-id>` and UID/GID 10002. Only the selected generation is mounted and authorized. The scheduler execution role can update only the UAT service. Standard SSM parameter values are provisioned outside Terraform. This section describes committed configuration, not a deployed-state claim.


Live UAT provisioning and acceptance on 2026-09-22 are recorded in the [operator runbook](../../implementations/uat-platform/README.md#live-acceptance--2026-09-22), separately from this configured topology. Generation 02 is active on the existing RDS; generation 01 remains quarantined.
