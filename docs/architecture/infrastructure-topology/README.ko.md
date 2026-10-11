# PharmNote 인프라 토폴로지

## 현재 결정 — 메인 전용, 2026-10-11

소유자 요청으로 UAT 운영을 종료한다. UAT API 라우트, 스테이지, 도메인 매핑, 프로세스, 게이트웨이, 마운트와 메인 역할의 공유 권한을 제거하고 수명 주기 작업을 차단한다. 독립 UAT 서비스의 희망 태스크 수는 0으로 유지하며 저장된 세대 데이터와 정적 웹 브랜치는 보존한다. 메인 전용 태스크는 512 CPU 단위/2048 MiB, 애플리케이션 컨테이너 1792 MiB, 기존 Java 힙 224 MiB, 공인 IPv4 1개를 사용한다. [배포 및 검증 기록](../../implementations/uat-retirement/README.md)에서 승인 구성과 실제 적용 증거를 구분한다. 아래 공유 태스크와 독립 UAT 설명은 과거 기록이다.

```mermaid
flowchart LR
    M["메인 API"] --> V["기존 VPC Link / ECS Cloud Map"]
    V --> A["메인 JVM :8080 — 컨테이너 1792 MiB"]
    subgraph T["메인 전용 Fargate 태스크 1개: 0.5 vCPU / 2 GiB / IPv4 1개"]
        A
        R["RDS 터널 — 예약 메모리 16 MiB"]
    end
    A --> D["기존 RDS / 메인 데이터베이스"]
    A --> F["기존 EFS / 메인 마운트"]
    U["UAT API: 스테이지 및 도메인 매핑 없음"]
```

## 동일 task 구성 — 2026-10-11 갱신

이전 배포 기록: 2026-10-10 19:11 KST에 동일 task 구성과 UAT 경로 전환을 확인했다. 두 API는 정상 응답하며, CPU 512 units·메모리 1024 MiB·공인 IPv4 하나를 사용하는 task 하나만 실행 중이다. 별도 UAT service는 계속 정지 상태다. [배포 검증 기록](../../implementations/uat-shared-task/README.md#live-verification--2026-10-10-1911-kst)을 참고한다.

`uat_shared_task_enabled=true`이면 아래 구성이 기존 도식의 별도 UAT task 구성을 대체한다. 두 API의 도메인/CORS와 공용 VPC Link는 유지하며 ECS가 Cloud Map 등록 하나를 관리한다. Main/UAT는 task IAM, 네트워크와 재시작을 공유하지만 프로세스별 자격증명, 데이터베이스와 파일 마운트는 분리한다. 기존 UAT service는 실행 수 0을 유지한다. 승인된 용량은 CPU 512 units·메모리 2048 MiB·공인 IP 하나이며, main/UAT 컨테이너 제한은 960/896 MiB, heap 상한은 224/128 MiB다. 2026-10-11 UAT 메모리 초과로 두 애플리케이션이 함께 재시작되어 메모리 증설을 승인했다. 공유 런타임의 readiness를 확인한 뒤 경로를 전환한다. [배포 절차](../../implementations/uat-shared-task/README.md)를 따른다.

```mermaid
flowchart LR
    M["Main API: main 선택값 고정"] --> V["기존 VPC Link / ECS Cloud Map"]
    U["UAT API: uat 선택값 고정"] --> V
    subgraph T["Fargate task 하나: 0.5 vCPU / 2 GiB / IPv4 하나"]
        G["Gateway :8080"] --> A["Main JVM 127.0.0.1:8081"]
        G --> B["UAT JVM 127.0.0.1:8082"]
    end
    V --> G
    A --> D["기존 RDS / 논리 DB 분리"]
    B --> D
    A --> F["기존 EFS / 마운트 분리"]
    B --> F
```

[English](README.md)

상태: 2026-09-29 기준 커밋된 프로토타입 아키텍처를 소스에 근거해 정리한 문서입니다.

이 문서는 `bootstrap/`과 `environments/prototype/`의 Terraform 전체를 시각적으로 설명합니다. 구성된 아키텍처를 나타내며, 해당 리소스가 현재 배포되어 있다는 증거는 아닙니다. 서비스 선정 이유는 [플랫폼 결정 문서](../prototype-platform/README.md), 운영 방법은 [배포 런북](../../implementations/prototype-deployment/README.md), 비용은 [비용 원장](../../operations/infrastructure-costs/README.ko.md)에서 확인합니다.

## 범위와 읽는 법

- 실선 화살표는 동기 요청, 제어, 데이터 경로를 나타냅니다.
- 점선 화살표는 선택 사항, 외부 연동, 수명 주기, 배치 관계를 나타냅니다.
- 원통형은 영속 또는 사용량 기반 스토리지이고, 사각형은 관리형 서비스, 프로세스, 경계입니다.
- `pharm-note.com`이 구성된 root이고 웹 앱은 apex와 `dapharm.pharm-note.com`에서 제공됩니다. `domain_name`을 명시적으로 비워 AWS 기본 endpoint fallback을 선택할 때만 DNS/TLS node가 사라집니다.
- Terraform은 ECS service의 desired count를 처음에 `0`으로 만듭니다. 이후 백엔드 배포 workflow가 `1`로 올리고 task definition과 count 변경을 소유합니다.
- Cloud Map은 대상 검색과 등록에 관여하지만 VPC Link와 ECS task 사이의 데이터 proxy는 아닙니다.

## 1. 런타임과 데이터 흐름

```mermaid
flowchart LR
    subgraph client ["클라이언트"]
        browser["웹 브라우저"]
        mobile["Expo 모바일 앱"]
        operator["권한이 있는 로컬 DB 운영자"]
    end

    subgraph gateway ["퍼블릭 전달 계층"]
        amplify["Amplify Hosting"]
        apiGateway["API Gateway HTTP API"]
    end

    subgraph service ["프라이빗 애플리케이션 경로"]
        vpcLink["API Gateway VPC Link"]
        cloudMap["Cloud Map 검색"]
        ecsBackend["ECS Fargate 백엔드"]
        rdsTunnel["쓰기 가능한 RDS 터널 사이드카"]
    end

    subgraph datastore ["상태와 텔레메트리"]
        postgres[("RDS PostgreSQL")]
        signatures[("EFS 비공개 서명")]
        secrets["Secrets Manager"]
        backendLogs[("CloudWatch 백엔드 로그")]
        apiLogs[("CloudWatch API 로그")]
    end

    subgraph external ["외부 수명 주기와 의존성"]
        backups["AWS Backup"]
        dependencies["AWS API와 HTTPS 의존성"]
        ses["Amazon SES 초대 전달"]
        recipient["초대 사용자 mailbox"]
        sessionManager["Systems Manager 포트 포워딩"]
    end

    browser -->|"SPA 로드"| amplify
    browser -->|"HTTPS API"| apiGateway
    mobile -->|"HTTPS API"| apiGateway
    operator -->|"IAM 인증 세션"| sessionManager
    sessionManager -->|"ECS Exec 터널"| rdsTunnel
    apiGateway -->|"HTTP proxy"| vpcLink
    vpcLink -->|"대상 검색"| cloudMap
    cloudMap -->|"SRV 대상 등록"| ecsBackend
    ecsBackend -->|"SQL 5432"| postgres
    rdsTunnel -->|"SQL 5432"| postgres
    ecsBackend -->|"NFS 2049"| signatures
    ecsBackend -->|"시작 시 읽기"| secrets
    ecsBackend -->|"로그 기록"| backendLogs
    apiGateway -->|"액세스 로그 기록"| apiLogs
    signatures -.->|"자동 백업"| backups
    ecsBackend -.->|"HTTPS 송신"| dependencies
    ecsBackend -.->|"기본 SES: task role 발송"| ses
    ses -.->|"인증된 초대"| recipient

    style client fill:#C2E5FF,stroke:#3DADFF
    style gateway fill:#DCCCFF,stroke:#874FFF
    style service fill:#FFE0C2,stroke:#FF9E42
    style datastore fill:#CDF4D3,stroke:#66D575
    style external fill:#D9D9D9,stroke:#B3B3B3
```

브라우저는 Amplify에서 정적 Vite SPA를 받습니다. 확장자가 없는 client-side route는 HTTP 200으로 `/index.html`에 rewrite되고 정적 asset 확장자는 제외되므로, React Router route를 직접 열어도 누락된 asset 오류를 숨기지 않고 정상적으로 로드합니다. 브라우저와 네이티브 앱은 같은 API base URL을 호출합니다. API Gateway는 백엔드의 유일한 퍼블릭 진입점입니다. `$default` route는 VPC Link와 Cloud Map service ARN을 사용하는 HTTP proxy integration입니다. ECS는 `pharmnote-prototype.internal` 프라이빗 namespace에 task IP와 port를 등록하고 해제합니다.

Spring Boot container는 `8080`에서 실행되고, `5432`로 PostgreSQL을 읽고 쓰며, 암호화된 EFS access point를 `2049`로 `/var/lib/pharmnote/private-data`에 마운트합니다. Execution role을 통해 Secrets Manager의 secret 하나에서 값 4개를 읽고, `awslogs` driver로 애플리케이션 로그를 기록합니다. API Gateway access log는 별도 log group에 구조화되어 저장됩니다. 두 log group의 보존 기간은 모두 14일입니다.

기본 SES provider와 custom domain이 활성화되면 backend는 Terraform이 관리하는 SES domain identity로 activation 초대를 발송합니다. Task role은 정확한 발신자 identity와 account가 sandbox 상태인 동안의 정확한 검증 수신자 identity ARN에 대해서만 `ses:SendEmail`을 호출할 수 있습니다. Policy는 발신자와 수신자도 제한하며 wildcard SES resource를 사용하지 않습니다. Terraform은 검증된 발신자 주소를 주입하고, 같은 계정에서 보내는 애플리케이션 요청은 위임 전용 SES v2 `FromEmailAddressIdentityArn`을 의도적으로 생략합니다. 발신자는 `invite@pharm-note.com`이고 activation link는 Dapharm 회사 hostname을 대상으로 합니다. SES는 outbound 전달만 담당하며 수신자 mailbox hosting과 inbound mail은 외부에 남습니다.

권한이 있는 로컬 데이터베이스 클라이언트는 `scripts/rds-tunnel.sh`로 task의 non-essential `rds-tunnel` sidecar에 IAM 인증 Systems Manager 세션을 엽니다. ECS Exec은 쓰기 가능한 container root filesystem이 필요하므로 애플리케이션 backend는 read-only를 유지하고, digest로 고정한 sidecar만 writable로 구성합니다. Sidecar에는 애플리케이션 secret과 persistent mount가 없습니다. 두 container는 task ENI와 security group을 공유하므로 sidecar는 기존 TCP `5432` rule로 private RDS endpoint에 연결할 수 있습니다. 로컬 클라이언트에는 `127.0.0.1:35432`만 보이며, 비밀번호는 필요할 때 Secrets Manager에서 읽고 터널 workflow는 이를 커밋하거나 출력하지 않습니다.

프로토타입과 격리된 UAT task definition은 비밀번호 없는 데모 관리자 바로가기를 명시적으로 활성화합니다. 애플리케이션은 고정된 `demo` tenant와 `admin` 계정, 정확한 frontend origin, 활성·잠금 해제 상태, IP별 rate limit, security audit를 계속 검사합니다. UAT에서는 현재 generation의 tester allowlist에 관리자 UUID가 포함되어 있어야 하며 UAT 전용 인증 정보만 발급합니다. 이 공개 데모 진입점은 호출자 본인의 신원을 인증하지 않습니다. 애플리케이션 기본값은 비활성화 상태로 유지하며, 다른 production 환경으로 예외를 확장하지 않습니다. 네트워크, 데이터베이스, 파일, 용량, 예약 종료 경계는 바뀌지 않습니다.

## 2. VPC, subnet, route, 보안 경계

```mermaid
flowchart LR
    internetClient["인터넷 클라이언트"]
    localOperator["권한이 있는 로컬 운영자"]
    publicApi["Regional API Gateway"]
    awsEndpoints["AWS API와 HTTPS 의존성"]
    sessionManager["Systems Manager"]

    subgraph vpc ["두 availability zone의 VPC 10.42.0.0/16"]
        internetGateway["Internet Gateway"]
        resolver["VPC DNS resolver"]

        subgraph publicTier ["퍼블릭 계층"]
            publicSubnets["퍼블릭 subnet 2개"]
            publicRoute["IGW 기본 route"]
            ecsTasks["Read-only backend와 writable tunnel sidecar가 있는 Fargate task"]
        end

        subgraph privateTier ["격리된 프라이빗 계층"]
            privateSubnets["프라이빗 subnet 2개"]
            privateRoute["기본 route 없음"]
            linkEnis["VPC Link ENI"]
            rdsInstance[("DB subnet group의 Single-AZ RDS")]
            efsTargets[("AZ별 EFS mount target")]
        end
    end

    internetClient -->|"HTTPS"| publicApi
    localOperator -->|"IAM 세션"| sessionManager
    sessionManager -->|"ECS Exec 데이터 채널"| ecsTasks
    publicApi -->|"Private integration"| linkEnis
    linkEnis -->|"SG 8080"| ecsTasks
    ecsTasks -->|"SG 5432"| rdsInstance
    ecsTasks -->|"SG 2049"| efsTargets
    ecsTasks -->|"TCP와 UDP 53"| resolver
    ecsTasks -->|"HTTPS 443"| internetGateway
    internetGateway -->|"인터넷 송신"| awsEndpoints
    publicSubnets --- publicRoute
    publicRoute --> internetGateway
    publicSubnets -.->|"Task 배치"| ecsTasks
    privateSubnets --- privateRoute
    privateSubnets -.->|"ENI 배치"| linkEnis
    privateSubnets -.->|"Subnet group"| rdsInstance
    privateSubnets -.->|"Mount target"| efsTargets

    style vpc fill:#F5F5F5,stroke:#B3B3B3
    style publicTier fill:#FFECBD,stroke:#FFC943
    style privateTier fill:#CDF4D3,stroke:#66D575
```

퍼블릭 subnet 2개와 프라이빗 subnet 2개의 CIDR은 VPC CIDR과 사용 가능한 첫 두 AZ에서 계산됩니다. 퍼블릭 subnet은 public IP를 자동 할당하고, internet gateway를 향하는 `0.0.0.0/0` route table을 공유합니다. 프라이빗 subnet은 기본 route가 없는 route table을 공유합니다. NAT Gateway와 interface VPC endpoint는 없습니다.

Fargate가 퍼블릭 subnet과 public IP를 쓰는 목적은 HTTPS 송신뿐입니다. Public IP가 있어도 backend security group이 VPC Link security group의 `8080`만 허용하므로 외부에서 `8080`으로 직접 접근할 수 없습니다. RDS subnet group은 두 프라이빗 subnet을 포함하지만 인스턴스는 비공개 Single-AZ입니다. EFS에는 AZ마다 프라이빗 mount target이 하나씩 있습니다.

ECS Exec은 tunnel sidecar의 기존 Systems Manager 대상 HTTPS 송신 경로를 사용하며 inbound security group rule을 추가하지 않습니다. 포트 포워딩된 PostgreSQL 트래픽은 공유 Fargate task network boundary 내부에서 시작되어 애플리케이션과 같은 TCP `5432` rule로 RDS에 도달합니다. 인터넷에서 RDS로 직접 이어지는 경로는 없습니다.

### Security group 계약

| 출발지 | 목적지 | 프로토콜/포트 | 규칙 |
| --- | --- | --- | --- |
| API Gateway VPC Link SG | Backend SG | TCP `8080` | 백엔드의 유일한 ingress |
| Backend SG | Database SG | TCP `5432` | PostgreSQL 전용 |
| Backend SG | EFS SG | TCP `2049` | NFS 전용 |
| Backend SG | VPC CIDR | TCP/UDP `53` | VPC DNS와 Cloud Map 조회 |
| Backend SG | IGW를 통한 `0.0.0.0/0` | TCP `443` | AWS API, image/runtime 의존성, 허용된 HTTPS 송신 |
| 인터넷 | Database SG 또는 EFS SG | 전체 | 허용 규칙 없음. 차단 |

Security group은 stateful이므로 반대 방향 ingress rule 없이 응답 트래픽을 허용합니다. Database와 EFS group은 애플리케이션 연결을 먼저 시작하지 않으므로 일반 egress rule을 선언하지 않습니다.

## 3. Bootstrap, identity, 배포 control plane

```mermaid
flowchart LR
    subgraph actors ["운영자와 GitHub workflow"]
        operator["승인된 운영자"]
        dbOperator["초대된 데이터베이스 운영자"]
        infraActions["Infrastructure Actions<br/>저장소 전용 self-hosted macOS runner"]
        backendActions["Backend Actions"]
        frontendActions["Frontend Actions"]
        mobileActions["Mobile Actions"]
    end

    subgraph bootstrap ["일회성 bootstrap"]
        bootstrapApply["Bootstrap Terraform"]
        oidc["GitHub OIDC provider"]
        terraformRole["Terraform GitHub role"]
    end

    subgraph state ["Remote state"]
        stateBucket[("Versioning된 S3 state")]
        stateKey["순환하는 KMS key"]
        stateLock["S3 native lockfile"]
    end

    subgraph deploy ["배포 및 사용자 접근 identity"]
        backendRole["Backend deploy role"]
        frontendRole["Frontend deploy role"]
        tunnelUser["전용 tunnel IAM user"]
        tunnelGroup["MFA가 강제된 tunnel operator group"]
        localLogin["AWS login 임시 credential"]
    end

    subgraph targets ["배포 대상"]
        prototype["Prototype Terraform resource"]
        ecr[("Immutable ECR image")]
        ecsService["ECS service와 task definition"]
        amplifyApp["Amplify app과 main branch"]
        tunnelTarget["DB secret 하나와 승인된 tunnel session"]
    end

    subgraph externalDelivery ["외부 모바일 전달"]
        expoEas["Expo EAS Build Update Submit"]
    end

    operator -->|"명시적 apply"| bootstrapApply
    dbOperator -->|"Password와 MFA"| localLogin
    tunnelUser -->|"인증"| localLogin
    tunnelUser -->|"소속"| tunnelGroup
    localLogin -->|"임시 credential"| tunnelGroup
    bootstrapApply --> stateBucket
    bootstrapApply --> stateKey
    bootstrapApply --> oidc
    bootstrapApply --> terraformRole
    stateKey -->|"암호화"| stateBucket
    stateBucket --- stateLock
    infraActions -->|"OIDC token"| oidc
    backendActions -->|"OIDC token"| oidc
    frontendActions -->|"OIDC token"| oidc
    mobileActions -.->|"Build update submit"| expoEas
    oidc -->|"정확한 subject"| terraformRole
    oidc -->|"정확한 subject"| backendRole
    oidc -->|"정확한 subject"| frontendRole
    terraformRole -->|"Plan과 apply"| prototype
    terraformRole -->|"State와 lock"| stateBucket
    terraformRole -->|"범위 제한 user lifecycle"| tunnelUser
    terraformRole -->|"범위 제한 group lifecycle"| tunnelGroup
    backendRole -->|"Push와 scan"| ecr
    backendRole -->|"등록과 update"| ecsService
    frontendRole -->|"수동 artifact 배포"| amplifyApp
    tunnelGroup -->|"조회 및 session 시작"| tunnelTarget
    prototype -.->|"API URL output"| expoEas

    style actors fill:#C2E5FF,stroke:#3DADFF
    style bootstrap fill:#FFECBD,stroke:#FFC943
    style state fill:#CDF4D3,stroke:#66D575
    style deploy fill:#DCCCFF,stroke:#874FFF
    style targets fill:#FFE0C2,stroke:#FF9E42
    style externalDelivery fill:#D9D9D9,stroke:#B3B3B3
```

Bootstrap은 계정 공용 GitHub OIDC provider를 생성하거나 재사용한 뒤, 암호화된 state bucket, KMS key/alias, infrastructure role을 만듭니다. 이 role은 정확한 prototype tunnel operator group과 전용 operator user path/name prefix만 관리할 수 있습니다. Terraform에 필요한 group policy, managed-policy attachment, membership, user lifecycle은 포함하지만 access key 생성과 account 전체 user/group 관리는 제외합니다. Main environment는 `prototype/terraform.tfstate` S3 backend key와 S3 native locking을 사용하며, DynamoDB locking은 의도적으로 사용하지 않습니다.

Infrastructure 저장소의 CI, security, 수동 plan, 수동 apply job은 GitHub-hosted fallback 없이 저장소 전용 `pharmnote-infrastructure-mac` self-hosted macOS ARM64 runner에서 실행됩니다. Plan과 apply는 단기 OIDC credential을 사용합니다. Apply는 정확한 문자열 `APPLY`와 `prototype-apply` GitHub environment 승인이 추가로 필요합니다. Backend와 frontend 저장소는 legacy 형식과 immutable 형식의 정확한 GitHub subject claim을 가진 서로 다른 role을 사용합니다.

- Backend role은 ECR repository 하나의 image를 게시·검사하고, task definition을 등록하고, ECS service 하나를 update하며, execution role과 task role만 전달할 수 있습니다.
- Frontend role은 app과 `main` branch, deployment, job 범위에서 Amplify deployment를 생성·시작하고 job을 조회할 수 있습니다.
- ECS execution role은 image를 가져오고 로그를 기록하며 secret 하나를 읽습니다.
- ECS task role은 지정된 EFS access point를 통해서만 mount와 write를 수행하고, tunnel sidecar의 ECS Exec agent가 사용하는 `ssmmessages` control/data channel 4개만 열 수 있습니다.

사용자 데이터베이스 운영자는 배포 identity와 분리합니다. Terraform은 승인된 GitHub username마다 영구 전용 IAM user를 만들고 tunnel operator group에 포함하며, 운영자를 Terraform에서 명시적으로 제거할 때까지 이 접근 권한을 유지합니다. 사용자는 일회성 console password를 변경하고 MFA를 등록한 뒤 AWS CLI `aws login`으로 갱신 가능한 로컬 session credential을 받습니다. Login session이 만료되어도 운영자를 다시 provision하지 않고 재인증하면 됩니다. MFA가 강제된 group은 prototype service와 RDS instance를 조회하고, database secret 하나를 읽고, 본인이 시작한 `AWS-StartPortForwardingSessionToRemoteHost` session만 시작하거나 종료할 수 있습니다. Access key, ECS update, ECS interactive shell, 배포, Terraform 권한은 없습니다.

Native mobile 전달은 Terraform과 AWS deployment IAM의 범위 밖입니다. Mobile 저장소는 build, runtime-compatible update, store submission에 Expo EAS를 사용하고, web client와 같은 `mobile_api_base_url` output을 사용합니다.

어떤 workflow나 사용자 운영자도 장기 AWS access key를 저장하지 않습니다. Terraform output이 각 저장소 workflow에 role ARN, repository/app/cluster 식별자, public URL, 생성된 tunnel operator IAM username을 제공합니다.

## 4. Route 53과 ACM 도메인 경로

```mermaid
flowchart LR
    start(["도메인 입력 확인"])
    domainDisabled{"domain_name을 명시적으로 비움?"}
    managedEndpoints["Amplify와 API Gateway 기본 endpoint 사용"]
    route53Registration["Route 53 Domains가 pharm-note.com 등록과 zone 생성"]
    zoneProvided{"route53_zone_id 설정?"}
    reuseZone["기존 public zone 재사용"]
    createZone["외부 등록 도메인 override용 보호 public zone 생성"]
    delegate["해당 외부 registrar에서 위임"]
    zoneReady["Hosted zone 준비"]
    frontendCert["us-east-1에 dapharm SAN을 포함한 pharm-note.com 인증서 요청"]
    apiCert["서울 리전에 api.pharm-note.com 인증서 요청"]
    frontendValidation["Apex와 dapharm validation record 생성"]
    apiValidation["API validation record 생성"]
    amplifyDomain["Apex와 dapharm을 Amplify main과 연결"]
    apiDomain["Regional API custom domain 생성"]
    apiAliases["A와 AAAA alias 생성"]
    emailIdentity["2048-bit Easy DKIM SES domain identity 생성"]
    mailDns["DKIM, bounce MAIL FROM MX/SPF, DMARC record 공개"]
    customEndpoints["Web, API, 인증된 초대 발신자 공개"]

    start --> domainDisabled
    domainDisabled -->|"예"| managedEndpoints
    domainDisabled -->|"아니요; pharm-note.com 기본"| zoneProvided
    route53Registration -.->|"zone ID 제공"| reuseZone
    zoneProvided -->|"예"| reuseZone
    zoneProvided -->|"아니요"| createZone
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

기본 구성은 `pharm-note.com`을 준비합니다. 퍼블릭 hosted zone, certificate, custom endpoint, SES identity, mail DNS, SES task-role permission을 만들지 않는 경로는 `domain_name`을 명시적으로 비운 fallback뿐입니다. Route 53 Domains는 명시적인 등록 구매 과정에서 hosted zone을 자동으로 만들고 위임합니다. 최종 Terraform plan에는 이 `route53_zone_id`를 입력해 기존 zone을 재사용해야 합니다. 보호된 zone을 새로 만들고 직접 위임하는 경로는 외부 registrar 도메인 override에만 유지하며, 중복 zone을 만들 수 있는 등록 전 `pharm-note.com` 검토 plan은 apply하지 않습니다.

Amplify에는 `pharm-note.com` apex와 subject alternative name `dapharm.pharm-note.com`을 포함한 `us-east-1` 인증서가 필요하고, `api.pharm-note.com` Regional API Gateway 인증서는 `ap-northeast-2`에 있어야 합니다. 둘 다 DNS validation 방식의 non-exportable public ACM certificate입니다. Amplify association은 빈 apex prefix와 `dapharm`을 모두 기존 `main` branch에 연결합니다. API Gateway는 TLS 1.2, `$default` stage mapping, dual-stack Route 53 A/AAAA alias를 사용합니다. Amplify 기본 origin, apex, Dapharm 회사 origin은 두 CORS 계층에서 계속 허용하고, 기존 API Gateway endpoint도 모바일 호환성과 rollback을 위해 활성화합니다.

SES는 2048-bit Easy DKIM이 설정된 `pharm-note.com` domain identity를 사용합니다. Route 53은 생성된 DKIM CNAME record 3개, custom MAIL FROM domain용 `bounce.pharm-note.com` MX/SPF record, monitoring policy `p=none`인 `_dmarc.pharm-note.com`을 공개합니다. MX 실패 시 기본 SES MAIL FROM으로 fallback하지 않고 message를 거부합니다. Account가 sandbox 상태인 동안 두 protected GitHub environment는 동일한 검증 수신자 JSON 목록을 제공하고, Terraform은 그 수신자 identity ARN만 추가해 `ses:Recipients`를 제한합니다. Production access가 활성화되면 목록을 다시 비웁니다. 이 record는 outbound 초대 전달을 인증하지만 mailbox를 만들지는 않습니다.

## 선택적 SMTP 초대 경로 — 2026-09-29

기본 provider는 SES다. SMTP를 선택해도 SES identity/DNS를 유지하고 전환 중에는 정확한 SES 발송 권한도 기본으로 유지한다. 백엔드 workflow가 검증된 최신 family 설정에 검토한 immutable image를 넣고 service를 갱신할 때까지 기존 배포 revision은 바뀌지 않는다. Terraform 등록만으로 전환되지 않으며 `:bootstrap` image를 직접 실행하면 안 된다. 전달 검증 후 명시적으로 `invitation_ses_send_enabled=false`를 설정할 때만 기존 권한을 제거하고, SES rollback 전에 먼저 복구한다.

```mermaid
flowchart LR
    owner["메일함 소유자: 비공개 자격 증명 등록"]
    smtpParams[("Standard SecureString 2개: main/invitation-smtp")]
    execution["Main ECS execution role: 정확한 GetParameters"]
    mainApp["Main backend: task 시작 시 자격 증명 복사"]
    smtpProvider["외부 인증 SMTP provider"]
    smtpRecipient["승인된 수신자 메일함"]
    owner -.->|"Terraform 외부; 기본 aws/ssm key"| smtpParams
    smtpParams -->|"정확한 ARN 2개만"| execution
    execution -->|"ECS secrets 주입"| mainApp
    mainApp -.->|"선택된 TLS port: STARTTLS 587 또는 implicit 465"| smtpProvider
    smtpProvider -.->|"초대 전달"| smtpRecipient
```

이 선택적 경로는 Terraform에서 메일함이나 자격 증명 값을 생성하지 않는다. Main egress는 선택한 SMTP port만 public IPv4로 허용하고 backend의 인증서/hostname 검증이 지정 provider 연결을 보호한다. 정확한 parameter 경로는 UAT operator가 읽을 수 있는 `/main/runtime/` prefix 밖에 있다. UAT에는 자격 증명이나 SMTP egress를 주지 않고 unconfigured를 유지하며 empty-domain mode는 SMTP를 거부한다. Secret 값 2개는 기존 AWS 관리 SSM key를 쓰는 Standard SecureString으로 Terraform 외부에서 등록한다. Customer-managed key나 Secrets Manager resource는 추가하지 않는다. Main execution-role 권한 부여가 task template 등록에 선행한다. 설정, 권한/전환 순서와 증거 경계는 [SMTP 운영 절차서](../../operations/invitation-smtp/README.md)를 따른다.

## Terraform 리소스 인벤토리

| 계층 | Terraform 관리 리소스 | 배치 또는 수명 주기 |
| --- | --- | --- |
| Bootstrap state | S3 bucket, versioning, KMS 암호화와 alias, public-access block, TLS-only bucket policy | 별도 bootstrap. Bucket과 key는 destroy 방지 |
| Bootstrap identity | 선택적 GitHub OIDC provider, Terraform GitHub role과 policy | 입력된 계정 provider가 있으면 재사용 |
| Network | VPC, internet gateway, 퍼블릭 subnet 2개, 프라이빗 subnet 2개, public/private route table과 association | `ap-northeast-2`, 사용 가능한 첫 두 AZ |
| Edge API | HTTP API, `$default` route/stage, HTTP proxy integration, VPC Link, API log group | 퍼블릭 API에서 private integration으로 연결. 초당 rate 50, burst 100 |
| Web | Apex와 `dapharm.pharm-note.com`의 Amplify app 및 `main` branch | 정적 수동 artifact 배포. Auto-build 비활성화 |
| Compute | ECS cluster, read-only backend와 writable non-essential tunnel sidecar를 포함한 0.5-vCPU/1-GiB task definition, ECS Exec이 활성화된 Fargate service, backend log group | 두 container가 하나의 task allocation을 공유. Desired count는 `0`에서 시작하고 이후 count와 revision은 배포가 관리 |
| Discovery | Cloud Map private DNS namespace와 SRV service | ECS가 instance 등록과 해제를 소유 |
| Image | Immutable ECR repository와 lifecycle policy | Push 시 scan, 최신 image 20개 유지 |
| Relational data | DB subnet group과 암호화된 RDS PostgreSQL | 비공개 Single-AZ, gp3 20 GiB, 자동 확장 상한 50 GiB, 7일 백업 |
| Private file | 암호화된 EFS, mount target 2개, access point, 자동 backup policy | General Purpose/bursting, 30일 후 Standard-IA 전환 |
| Secret | 생성된 DB password, JWT secret, signature key, Secrets Manager secret/version 하나 | Secret 값은 민감한 Terraform state에 남음 |
| Runtime identity | ECS execution role/policy와 ECS task role/policy | Execution role은 secret 조회, task role은 EFS 접근, tunnel sidecar의 ECS Exec message-channel action 4개, 정확한 발신자 및 임시 sandbox 수신자 identity의 `ses:SendEmail` 수행 |
| 사용자 데이터베이스 identity | 영구 전용 tunnel IAM user, operator group, MFA 강제 inline policy, `SignInLocalDevelopmentAccess` attachment | 갱신 가능한 browser 인증 로컬 session 사용. Secret 하나와 승인된 port-forwarding session만 허용. Console login profile은 Terraform state 외부에서 관리 |
| Deployment identity | 저장소 범위 infrastructure/backend/frontend OIDC role과 policy | Static AWS credential 없음. Infrastructure IAM 관리는 PharmNote role/policy와 정확한 tunnel operator group 및 전용 user prefix로 제한 |
| 외부 모바일 전달 | Expo EAS Build, Update, Submit | Terraform 외부. `mobile_api_base_url` 사용 |
| 퍼블릭 DNS/TLS | ID로 재사용하는 Route 53 등록 생성 `pharm-note.com` zone, ACM 인증서 2개와 validation, apex 및 `dapharm.pharm-note.com` Amplify association, `api.pharm-note.com` custom domain/mapping, A/AAAA alias | 기본 구성. 회사 hostname은 `tenant_frontend_subdomain`을 명시적으로 비워 끌 수 있고, 모든 custom resource는 empty-domain fallback에서 생략 |
| 초대 이메일 | SES v2 domain identity, Easy DKIM, custom MAIL FROM, DKIM CNAME record 3개, MAIL FROM MX/SPF, DMARC, ECS 발신 설정, 임시 검증 수신자 sandbox allowlist | `invite@pharm-note.com`의 outbound 초대. Empty-domain fallback에서 모든 resource와 runtime 값 생략 |
| 선택적 SMTP 초대 | 조건부 main execution-role exact-parameter policy, 선택 port egress, ECS SMTP 설정 및 secret ARN reference 2개 | 외부 mailbox/provider와 operator-created Standard SecureString. Terraform credential 값 없음. 명시적 전환 후 제거까지 SES 권한 유지. UAT/no-domain에서 없음 |

## 아키텍처에 명시적으로 없는 구성

Terraform이 만들지 않는 다음 항목은 다이어그램에도 의도적으로 표시하지 않았습니다.

- NAT Gateway, ALB/NLB, interface VPC endpoint, bastion host, 퍼블릭 RDS endpoint 없음
- Kubernetes/EKS, Redis/ElastiCache, queue, event bus, Lambda, WAF, multi-region failover 없음
- 두 번째 상시 ECS task, RDS Multi-AZ standby, read replica 없음
- 비공개 서명용 S3 bucket 없음. EFS가 persistence 경계
- DynamoDB state lock table 없음. S3 backend lockfile이 기준
- Route 53 registrar resource 없음. `.kr` 갱신과 registrar 위임은 AWS 외부의 운영자 작업
- Mailbox hosting, inbound SES receipt rule, Mail Manager, dedicated IP, Virtual Deliverability Manager, campaign delivery service 없음
- PR에서 자동 실행되는 Terraform apply와 장기 AWS access key 없음

이 구성 중 하나를 도입하면 두 토폴로지 문서, 플랫폼 결정, 비용 원장, 영향을 받는 런북을 같은 변경에서 갱신해야 합니다.

## 소스 맵과 유지보수 계약

| 관심사 | 기준 소스 |
| --- | --- |
| Bootstrap, state, infrastructure role | [`bootstrap/`](../../../bootstrap/) |
| Network와 security group rule | [`network.tf`](../../../environments/prototype/network.tf), [`security.tf`](../../../environments/prototype/security.tf) |
| API와 service discovery 경로 | [`api_gateway.tf`](../../../environments/prototype/api_gateway.tf), [`service_discovery.tf`](../../../environments/prototype/service_discovery.tf) |
| ECS runtime과 IAM | [`ecs.tf`](../../../environments/prototype/ecs.tf), [`ecs_iam.tf`](../../../environments/prototype/ecs_iam.tf) |
| RDS, EFS, secret, ECR, Amplify | [`database.tf`](../../../environments/prototype/database.tf), [`storage.tf`](../../../environments/prototype/storage.tf), [`secrets.tf`](../../../environments/prototype/secrets.tf), [`ecr.tf`](../../../environments/prototype/ecr.tf), [`amplify.tf`](../../../environments/prototype/amplify.tf) |
| 퍼블릭 domain과 certificate | [`domains.tf`](../../../environments/prototype/domains.tf) |
| 초대 identity, 인증 DNS, 발송 permission | [`email.tf`](../../../environments/prototype/email.tf), [`invitation_smtp.tf`](../../../environments/prototype/invitation_smtp.tf), [`ecs.tf`](../../../environments/prototype/ecs.tf) |
| Deployment role과 export 계약 | [`deployment_iam.tf`](../../../environments/prototype/deployment_iam.tf), [`outputs.tf`](../../../environments/prototype/outputs.tf) |
| Private RDS 운영자 접근 | [`scripts/rds-tunnel.sh`](../../../scripts/rds-tunnel.sh), [RDS 접근 런북](../../operations/rds-access/README.md) |
| Plan, apply, lint, security gate | [`.github/workflows/`](../../../.github/workflows/) |

모든 아키텍처 변경은 소스를 근거로 Mermaid node와 edge를 갱신하고, 이 문서와 [영문 문서](README.md)를 같은 상태로 유지해야 합니다. 현재 구성, 선택 사항, 런타임 소유, 명시적으로 없는 구성을 구분해야 합니다. AWS service가 문장에 등장한다는 이유만으로 node를 추가하지 말고, 커밋된 구성에서 생성되거나 호출되거나 필수인 경우에만 표시합니다.

## 선택적 UAT 경계

```mermaid
flowchart LR
  workflow["보호된 인프라 워크플로"] --> operator["일회성 UAT 운영 태스크"]
  workflow --> recovery["일회성 main 복구"]
  registry["운영 ECR / 최근 5개 버전"] --> operator
  operator --> mainDb["main 데이터베이스 / 쓰기 차단 읽기"]
  operator --> candidate["후보 및 활성 UAT 데이터베이스"]
  operator --> mainFiles["main EFS 접근점 / 읽기 전용"]
  operator --> uatFiles["UAT 세대 접근점 / 읽기·쓰기"]
  operator --> evidence["기존 S3 및 KMS / 집계 검증 증거"]
  operator --> parameters["Standard SSM / 런타임·세대 자격 증명"]
  operator --> capacity["RDS CloudWatch 용량 지표"]
  operator --> stop["일회성 UAT 종료"]
  operator --> uatService["UAT ECS 서비스 / 태스크 0개 또는 1개"]
  stop --> uatService
  recovery --> mainService["main ECS 서비스"]
  migration["일회성 main 마이그레이션 / 공유 데이터베이스 잠금"] --> mainDb
```

`uat_operator.tf`의 일회성 운영 태스크는 최근 5개 버전을 보관하는 별도 불변 ECR 저장소, 유지보수용 기존 백엔드 보안 암호, 세대별 Standard SSM 파라미터, 기존 암호화 상태 버킷의 `prototype/uat/` 집계 검증 매니페스트를 사용한다. UAT 네트워크·보안 그룹을 공유하며 main EFS는 읽기 전용, 후보 접근점은 읽기·쓰기로 마운트한다. 파일 시스템 정책은 무관한 역할·익명 주체, 비암호화 접근, main/UAT의 다른 접근점 마운트, 운영 태스크의 후보 외부 쓰기를 거부한다. 복제·시작 전 RDS CloudWatch 용량 지표를 확인한다. `uat_main_migration.tf`는 애플리케이션 AWS 권한이 없는 별도의 실행 시간 제한 소유자 자격 증명 태스크를 추가한다. main 권한 전환 이후 모든 애플리케이션 컨테이너는 실행 전용 자격 증명을 사용한다. 상시 운영 태스크 서비스는 생성하지 않는다.

보호된 인프라 워크플로가 복제·승격·롤백·시작·종료를 소유한다. 백엔드 UAT 배포는 이미지만, 프런트엔드 UAT 배포는 Amplify `uat` 브랜치만 게시할 수 있다. main 마이그레이션과 모든 UAT 작업은 하나의 PostgreSQL advisory lock을 공유한다. 독립적인 main 복구 역할은 main의 desired count만 복구하며 자동 종료 역할은 UAT만 종료한다. 두 역할을 분리한다. 초기 리소스 생성은 main 권한 전환 전에 가능하지만 UAT 시작은 실제 main 배포 상태를 검증하고 소유자 자격 증명이 남은 런타임을 거부한다.

`uat.tf`, `uat_domains.tf`, `uat_deployment_iam.tf`는 `uat.pharm-note.com`의 Amplify `uat` 브랜치와 `uat-api.pharm-note.com`의 별도 HTTP API를 조건부로 구성한다. 기존 VPC Link, ECS 클러스터와 비공개 네임스페이스를 공유하며 별도 `backend-uat` 서비스만 연결한다. 0.5 vCPU/1 GiB 서비스의 초기 태스크 수는 0이다. 데이터베이스는 기존 RDS 호스트의 동일한 5432 포트에 있는 `pharmnote_uat`를 사용한다. EFS는 `/uat/<clone-id>`와 UID/GID 10002의 전용 접근점을 사용한다. 선택된 복제 세대만 마운트하고 접근을 허용한다. 자동 종료 역할은 UAT 서비스만 수정할 수 있다. Standard SSM 파라미터 값은 Terraform 외부에서 관리한다. 이 설명은 코드 구성의 의미이며 실제 배포 완료 증거가 아니다.


2026-09-22 UAT 실제 배포 및 검증 결과는 [운영 절차서](../../implementations/uat-platform/README.md#live-acceptance--2026-09-22)에 별도로 기록했다. 기존 RDS의 02 세대가 활성 상태이며, 미승인 01 세대는 격리 보존한다.
