# PharmNote 인프라 비용 원장

## 현재 결정 — UAT 운영 종료, 메인 0.5 vCPU / 2 GiB

2026-10-11 소유자는 공유 태스크 증설 대신 UAT 운영 종료를 요청했다. 메인 전용 태스크 1개의 메모리는 2 GiB로 유지하므로 월 730시간 기준 컴퓨팅 추정액은 **$24.455/월**, 기존 1 GiB 태스크 대비 **+$3.7303/월**이다. 별도 UAT 컴퓨팅은 실행하지 않으며 보존한 저장 공간과 정적 호스팅에는 기존 요금이 적용된다. [운영 종료 및 실제 검증 기록](../../implementations/uat-retirement/README.md)을 참조한다. 아래 공유 런타임 가정은 과거 기록이다.

[English](README.md)

현재 승인된 변경(2026-10-11): 동일 task 구성은 0.5 vCPU/2 GiB를 사용하며 실행 task와 공인 IPv4는 각각 하나다. 재확인한 서울 Linux/x86 단가로 compute는 월 $24.46이며, 730시간 기준 $3.73 증가한다. 실제 배포 검증은 shared-task 런북에 기록한다. 아래 기존 1 GiB 합계는 해당 날짜의 추정치다. [메모리 증설 계산](#동일-task-메모리-증설--2026-10-11)을 참고한다.

이전 관측(2026-10-10 19:11 KST): 기존 0.5 vCPU·1 GiB Fargate task 하나와 공인 IPv4 하나로 main/UAT API를 제공했다. 별도 UAT service는 실행 수 0이었다. RDS, 로드 밸런서, NAT, 유료 보안 암호 또는 실행 중인 task를 추가하지 않았다. [이전 배포 검증](../../implementations/uat-shared-task/README.md#live-verification--2026-10-10-1911-kst)을 참고한다.

이전 기준(2026-08-23): 구성 기준 추정치. 2026-08-23에 `pharm-note.com` apex/API DNS/TLS 경로를 적용·관측했고, 고정비가 늘지 않는 `dapharm.pharm-note.com` 확장은 구성했지만 아직 apply하지 않았습니다. 이 문서는 청구서가 아니며 Cost Explorer는 조회하지 않았습니다.

이 문서는 [프로토타입 아키텍처](../../architecture/prototype-platform/README.md)에 대응하는 비용 원장입니다. 커밋된 Terraform 구성이 만들 비용을 기록하며, AWS 청구액을 보장하지는 않습니다. 실제 비용은 실행 중인 태스크 수, 저장 용량, 요청 수, 데이터 전송량, 할인, 크레딧, 세금, 이 저장소 밖에서 만든 리소스에 따라 달라집니다.

## 산정 기준

| 항목 | 기록값 |
| --- | --- |
| 가격 확인일 | 핵심 AWS 단가는 2026-08-13, Route 53 Domains `.com`·Route 53 DNS·ACM·환율 근거는 2026-08-23 Asia/Seoul 재확인 |
| Terraform 기준 | 등록 시 자동 생성된 hosted zone을 재사용해 승인된 domain apply를 수행했고, apply 후 refresh plan은 변경 없음. 아직 merge하지 않은 PR #50/#51에 기본 domain stack이 있고 Dapharm 확장은 그 tip에서 이어짐 |
| 기본 리전 | Asia Pacific (Seoul), `ap-northeast-2` |
| 인증서 보조 리전 | US East (N. Virginia), `us-east-1` |
| 통화 | AWS 세전 USD 정가 |
| 월 환산 기준 | 730시간. 스토리지는 각 서비스가 고지한 GB-month 단위 적용 |
| 할인 | 미적용. Free Tier, 크레딧, Savings Plans, Reserved Instances, 개별 계약 할인 제외 |
| 세금과 환율 | 제외. 한국 부가세가 적용되면 `USD 소계 × 청구서 환율 × 1.10`으로 계산 |
| 가격 근거 | AWS Price List API/서비스 가격, Route 53 Domains live 가용성/가격 API, 2026-08-21 KB 최종 기준 환율 |
| 실환경 근거 | 등록 성공과 auto-renew 활성화, hosted zone `Z04499632K1VT0S8NJYB3`, 발급 완료 ACM 인증서 2개, 사용 가능한 API custom domain과 Amplify association, 실행 중 ECS task 1개를 관측. Cost Explorer는 조회하지 않음 |

이 추정치에 반영한 Terraform 기본값은 다음과 같습니다.

- RDS PostgreSQL `db.t4g.micro`, Single-AZ, gp3 20 GiB, 7일 백업, 최대 50 GiB 스토리지 자동 확장
- 0.5 vCPU와 메모리 1 GiB인 ECS 태스크 정의 1개. Terraform 최초 적용 시 desired count는 `0`이며, 백엔드 배포가 `1`로 올림
- 실행 중인 Fargate 태스크마다 퍼블릭 IPv4 1개
- 30일 뒤 Standard-IA로 전환하고 자동 백업을 사용하는 EFS 1개
- 보존 기간이 14일인 CloudWatch 로그 그룹 2개
- Secret 1개, 이미지 최대 20개를 보관하는 ECR 저장소 1개, Amplify 정적 웹 앱 1개
- 자동 순환하는 고객 관리형 KMS 키 1개로 암호화한 Terraform state S3 버킷 1개
- Cloud Map 프라이빗 DNS namespace 1개
- 같은 Amplify branch의 `pharm-note.com`과 구성된 `dapharm.pharm-note.com`, 그리고 API Gateway의 `api.pharm-note.com`, Route 53 Domains 등록 1개, 퍼블릭 Route 53 hosted zone 1개, non-exportable ACM certificate 2개

## 월 비용 시나리오 요약

아래 합계는 트래픽이나 실제 바이트 수 없이도 계산할 수 있는 고정비와 용량 기반 비용입니다. 다음 절의 사용량 공식을 별도로 더해야 합니다.

| 시나리오 | RDS | KMS | Secret | DNS zone | Fargate | 퍼블릭 IPv4 | Cloud Map 태스크 | 월 추정 소계 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 미적용 | $0.00 | $0.00 | $0.00 | $0.00 | $0.00 | $0.00 | $0.00 | **$0.00** |
| 명시적 no-domain fallback, 백엔드 중지 | $20.87 | $1.00 | $0.40 | $0.50 | $0.00 | $0.00 | $0.00 | **$22.77** |
| 명시적 no-domain fallback, 태스크 1개 24시간 실행 | $20.87 | $1.00 | $0.40 | $0.50 | $20.72 | $3.65 | $0.10 | **$47.24** |
| `pharm-note.com` 구성, 백엔드 중지 | $20.87 | $1.00 | $0.40 | $1.00 | $0.00 | $0.00 | $0.00 | **$23.27** |
| `pharm-note.com` 구성, 태스크 1개 24시간 실행 | $20.87 | $1.00 | $0.40 | $1.00 | $20.72 | $3.65 | $0.10 | **$47.74** |

현재 관측된 runtime은 태스크 1개 시나리오입니다. Capacity 소계는 **월 $47.74**이며 연 $16 등록비를 월별로 배분하면 **월 $1.33**이 추가되어, traffic, log, EFS/S3/ECR storage, backup, 세금, 환전 spread, credit 전 실질 월 환산액은 **$49.07**입니다. 퍼블릭 zone의 연 $6은 이미 $47.74 소계에 포함되므로 다시 더하면 안 됩니다.

시간이 지나면서 반드시 반영해야 할 항목은 다음과 같습니다.

- 2026-08-23 Route 53 Domains 등록이 **세전 연 $16**에 성공했습니다. Auto-renew가 활성화되었고 기록된 만료일은 2027-08-23이며, live 갱신 가격도 연 $16이었습니다. 등록과 갱신 비용은 환불되지 않습니다.
- 퍼블릭 Route 53 hosted zone은 **월 $0.50, 연 $6.00(세전)**입니다. 따라서 도메인 관련 고정비는 **세전 연 $22.00**이고 ACM certificate 2개와 `api`, `dapharm` subdomain의 별도 고정비는 $0입니다. 2026-08-21 KB 기준환율 1 USD = 1,387.90원을 적용하면 AWS VAT나 카드 환전 spread 전 약 30,534원입니다.
- `enable_key_rotation = true`이므로 state KMS 키는 첫 번째 순환 후 약 $2/월, 두 번째 순환 후 약 $3/월이 됩니다. 순환 가산 비용은 그 이후 더 늘지 않습니다. 해당 시점부터 모든 적용 시나리오에 각각 $1, $2를 더해야 합니다.
- 태스크 1개가 730시간 내내 실행된 경우입니다. 배포, 교체, 월 중간 시작·중지 때문에 실제 청구액은 달라집니다.
- 기존 퍼블릭 hosted zone을 재사용하면 이 스택에서 새로 발생하는 비용은 $0이지만, 계정에는 여전히 zone당 $0.50가 청구됩니다. PharmNote 전용 zone이면 이 프로젝트 비용으로 배분해야 합니다.

## 서비스별 상세 원장

### RDS PostgreSQL

현재 구성: [`database.tf`](../../../environments/prototype/database.tf), [`variables.tf`](../../../environments/prototype/variables.tf)

| 비용 요인 | 서울 리전 단가 | 현재 수량 | 현재 월 추정액 |
| --- | ---: | ---: | ---: |
| `db.t4g.micro`, Single-AZ PostgreSQL | DB 시간당 $0.025 | 730시간 | $18.25 |
| gp3 프로비저닝 스토리지 | GiB-month당 $0.131 | 20 GiB | $2.62 |
| 자동 백업 스토리지 | 인스턴스가 실행 중이면 프로비저닝 DB 스토리지의 100%까지 포함 | 한도 내로 가정 | $0.00 |
| 한도 초과 자동 백업과 보존 스냅샷 | GiB-month당 $0.095 | 사용량에 따라 변동 | `초과 백업 GiB × $0.095` |
| gp3 기본 IOPS/처리량 | 포함. `iops`, `storage_throughput`을 별도로 지정하지 않음 | — | $0.00 |

현재 RDS 소계는 초과 백업, 스냅샷, 데이터 전송, Performance Insights 장기 보존, Extended Support를 제외하고 **$20.87/월**입니다.

#### 인스턴스 클래스와 가용성 업그레이드 표

모든 행은 730시간과 gp3 20 GiB를 기준으로 합니다. “증가액”은 현재 Single-AZ `db.t4g.micro`의 $20.87과 비교한 값입니다.

| 구성 | 인스턴스 클래스 | 컴퓨팅/시간 | 컴퓨팅/월 | 스토리지/월 | 합계/월 | 증가액/월 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Single-AZ | `db.t4g.micro` | $0.025 | $18.25 | $2.62 | **$20.87** | — |
| Single-AZ | `db.t4g.small` | $0.051 | $37.23 | $2.62 | **$39.85** | +$18.98 |
| Single-AZ | `db.t4g.medium` | $0.102 | $74.46 | $2.62 | **$77.08** | +$56.21 |
| Single-AZ | `db.t4g.large` | $0.203 | $148.19 | $2.62 | **$150.81** | +$129.94 |
| Multi-AZ | `db.t4g.micro` | $0.051 | $37.23 | $5.24 | **$42.47** | +$21.60 |
| Multi-AZ | `db.t4g.small` | $0.102 | $74.46 | $5.24 | **$79.70** | +$58.83 |
| Multi-AZ | `db.t4g.medium` | $0.203 | $148.19 | $5.24 | **$153.43** | +$132.56 |
| Multi-AZ | `db.t4g.large` | $0.406 | $296.38 | $5.24 | **$301.62** | +$280.75 |

가격을 다시 조회하지 않고 이 표의 값을 승인 근거로 복사하면 안 됩니다. Graviton 외 클래스, Multi-AZ DB cluster, Reserved Instance, 다른 엔진은 SKU가 다릅니다.

#### 스토리지 증가와 지속 비용

| gp3 할당량 | Single-AZ 월 스토리지 비용 | 20 GiB 대비 증가액 |
| ---: | ---: | ---: |
| 20 GiB | $2.62 | — |
| 50 GiB, 현재 자동 확장 상한 | $6.55 | +$3.93 |
| 100 GiB | $13.10 | +$10.48 |

`max_allocated_storage` 상한만 높인다고 상한 전체가 과금되지는 않습니다. 자동 확장으로 `allocated_storage`가 늘어나면 실제 할당량이 과금되며, RDS 스토리지는 같은 인스턴스에서 다시 줄일 수 없습니다. 적용 후 실제 할당량을 기록해야 합니다. DB를 삭제한 뒤에도 final snapshot은 GiB-month당 $0.095로 계속 과금됩니다. 메이저 엔진 버전도 기록해야 합니다. 표준 지원이 끝난 버전을 유지하면 Terraform 용량이 그대로여도 RDS Extended Support의 vCPU 시간 요금이 붙을 수 있습니다.

### ECS Fargate, 퍼블릭 IPv4, Cloud Map

현재 구성: [`ecs.tf`](../../../environments/prototype/ecs.tf), [`service_discovery.tf`](../../../environments/prototype/service_discovery.tf)

태스크는 기본 Linux/x86 Fargate 플랫폼을 사용합니다.

```text
태스크 1개 컴퓨팅/시간 = (0.5 vCPU × $0.04656) + (1 GiB × $0.00511) = $0.02839
태스크 1개 컴퓨팅/월 = $0.02839 × 730 = $20.72
태스크 1개 퍼블릭 IPv4/월 = $0.005 × 730 = $3.65
등록된 Cloud Map 태스크 1개/월 = $0.10
태스크 1개 상시 실행/월 = 로그, 요청, 전송량을 제외하고 $24.47
```

| 한 달 내내 실행한 desired count | Fargate | 퍼블릭 IPv4 | Cloud Map resource | 태스크 고정비 소계 |
| ---: | ---: | ---: | ---: | ---: |
| 0 | $0.00 | $0.00 | $0.00 | **$0.00** |
| 1 | $20.72 | $3.65 | $0.10 | **$24.47** |
| 2 | $41.45 | $7.30 | $0.20 | **$48.95** |
| 3 | $62.17 | $10.95 | $0.30 | **$73.32** |

Fargate에는 임시 스토리지 20 GiB가 포함되며, 현재 태스크는 추가 임시 스토리지를 설정하지 않습니다. ECS desired count와 task definition은 배포가 관리하므로 Terraform lifecycle의 `ignore_changes` 대상입니다. 따라서 `terraform plan`에 비용 변경이 없어도 AWS 런타임을 확인해야 합니다. Cloud Map은 등록 리소스당 $0.10/월 외에 API 호출 100만 건당 $1.00가 부과됩니다.

### API Gateway와 네트워크

| 비용 요인 | 단가 | 예시 |
| --- | ---: | ---: |
| HTTP API 요청, 월 3억 건까지 | 100만 건당 $1.23 | 100만 건 = $1.23, 1,000만 건 = $12.30 |
| 계정에 적용되는 무료 전송량을 초과한 백엔드/API 인터넷 송신 | 최초 10 TiB 구간 GiB당 $0.126 | 10 GiB = 상위 구간 적용 전 $1.26 |
| AWS가 과금 경로로 분류하는 리전 내부/AZ 간 전송 | 과금되는 각 방향 GiB당 $0.01 | 산정 전에 ECS와 RDS의 AZ 배치를 확인 |
| API Gateway VPC Link | 별도 고정 시간 요금 없음 | 고정비 $0.00 |

HTTP API의 과금 요청 수는 payload 크기의 영향도 받습니다. 512 KB가 넘는 payload는 512 KB 단위로 요청 수가 추가 계산되므로, 클라이언트 호출 한 번이 과금 요청 여러 건이 될 수 있습니다. VPC, subnet, route table, internet gateway, security group, network ACL 동작에는 별도 고정 시간 요금이 없습니다. NAT Gateway, load balancer, interface endpoint, Elastic IP는 의도적으로 사용하지 않습니다. 하나라도 추가하면 병합 전에 고정 시간 요금과 데이터 처리 비용을 새 행으로 기록해야 합니다.

### EFS와 AWS Backup

현재 구성: [`storage.tf`](../../../environments/prototype/storage.tf)

| 비용 요인 | 서울 리전 단가 | 공식/예시 |
| --- | ---: | ---: |
| EFS Standard 스토리지 | GiB-month당 $0.33 | 활성 데이터 10 GiB = $3.30 |
| 30일 후 EFS Standard-IA 스토리지 | GiB-month당 $0.0272 | 저빈도 데이터 10 GiB = $0.27 |
| IA 읽기 또는 쓰기 액세스 | 전송 GiB당 $0.011 | 10 GiB 액세스 = $0.11 |
| EFS warm backup 스토리지 | GiB-month당 $0.055 | 과금 백업 데이터 10 GiB = $0.55 |
| Bursting throughput | 프로비저닝 처리량 요금 없음 | 고정비 $0.00 |

수명 주기로 전환되기 전 30일이 무료인 것은 아닙니다. 작은 파일의 과금 단위, 파일 변경량, 증분 백업 블록, 보존 기간, 복원 작업 때문에 논리 파일 크기와 과금 바이트가 달라질 수 있습니다. Mount target 2개와 access point에는 별도 시간 요금이 없습니다.

### Amplify Hosting

현재 구성: [`amplify.tf`](../../../environments/prototype/amplify.tf)

| 비용 요인 | 서울 리전 단가 | 현재 동작 |
| --- | ---: | --- |
| 배포 아티팩트 저장 | GiB-month당 $0.023 | 사용량에 따라 변동 |
| 정적 데이터 송신 | GiB당 $0.15 | 1 GiB = $0.15, 10 GiB = $1.50, 100 GiB = $15.00 |
| Standard 빌드 시간 | 분당 $0.01 | 자동 빌드를 끄고 GitHub에서 `dist`를 업로드하므로 $0 예상 |
| Hosting compute 요청/실행 시간 | 정적 Vite 앱에는 해당하지 않음 | 현재 아키텍처에서 $0.00 |

Amplify 저장소 빌드, SSR, WAF, 추가 branch를 활성화하면 해당 SKU를 추가해야 합니다. Domain association 자체에는 별도 요금이 없으며, 퍼블릭 hosted zone과 인증서 비용은 아래에서 다룹니다.

### ECR

현재 구성: [`ecr.tf`](../../../environments/prototype/ecr.tf)

Private image 저장 비용은 **GiB-month당 $0.10**입니다. Lifecycle rule은 이미지를 최대 20개 보관하지만, 실제 용량은 압축 레이어 공유와 이미지 크기에 따라 달라집니다. 예를 들어 서로 다른 300 MiB 이미지 20개는 레이어 중복 제거 전 최대 약 5.86 GiB, **$0.59/월**이고, 서로 다른 500 MiB 이미지 20개는 최대 약 9.77 GiB, **$0.98/월**입니다. 같은 리전의 ECS pull에는 ECR 인터넷 송신 요금이 추가되지 않습니다. 현재 basic scan-on-push만 사용하며 Amazon Inspector enhanced scanning은 사용하지 않습니다.

### CloudWatch Logs

현재 구성: [`ecs.tf`](../../../environments/prototype/ecs.tf), [`api_gateway.tf`](../../../environments/prototype/api_gateway.tf)

| 비용 요인 | 서울 리전 단가 | 월 유입량이 일정할 때의 예시 |
| --- | ---: | ---: |
| Standard 로그 수집 | GiB당 $0.76 | 1 GiB = $0.76 |
| Standard 로그 저장 | GiB-month당 $0.0314 | 월 1 GiB 유입, 14일 평균 보존 ≈ $0.01 |
| Logs Insights 스캔 | 스캔 GiB당 $0.0076 | 100 GiB 스캔 = $0.76 |

보존 기간이 14일일 때 정상 상태의 근사식은 `월 유입 GiB × ($0.76 + 14/30 × $0.0314)`이며, Logs Insights를 제외하고 **유입 GiB당 약 $0.775**입니다. 보존 기간은 저장 비용만 줄이고 수집 비용은 줄이지 않습니다. API access log는 요청마다 한 건이 생기며, 백엔드 로그 레벨이 이 비용을 좌우할 수 있습니다.

### Secrets Manager

Secret 1개는 **$0.40/월**, API 호출은 **10,000건당 $0.05**입니다. 애플리케이션 값 4개를 같은 secret의 JSON key로 보관하므로 고정 secret 요금이 4개 발생하지 않습니다. 새 secret, 리전 간 replica, rotation Lambda를 추가하면 별도 행을 만들어야 합니다.

### Terraform state: S3와 KMS

현재 구성: [`bootstrap/main.tf`](../../../bootstrap/main.tf)

| 비용 요인 | 서울 리전 단가 | 현재 추정 |
| --- | ---: | ---: |
| S3 Standard, 최초 50 TiB | GiB-month당 $0.025 | 일반적인 state는 $0.01 미만이지만 버전 기록은 계속 쌓임 |
| S3 PUT/COPY/POST/LIST | 1,000건당 $0.0045 | 사용량에 따라 변동 |
| S3 GET과 기타 Tier-2 요청 | 10,000건당 $0.0035 | 사용량에 따라 변동 |
| 순환 전 고객 관리형 KMS 키 | 월 $1.00 | $1.00 |
| 첫 번째 키 순환 | 월 $1.00 추가 | 키 비용이 월 $2.00로 증가 |
| 두 번째 이후 키 순환 | 월 $1.00가 한 번 더 추가된 뒤 상한 | 키 비용은 최대 월 $3.00 |
| 대칭형 KMS API 호출 | 10,000건당 $0.03 | S3 Bucket Key가 요청량을 줄임 |

S3 versioning은 의도된 구성입니다. 이전 state version과 delete marker가 자동으로 사라진다고 가정하지 말고 실제 용량을 확인해야 합니다.

### Route 53, 도메인 등록, ACM

현재 구성: [`domains.tf`](../../../environments/prototype/domains.tf). 기본값 `domain_name = "pharm-note.com"`은 퍼블릭 DNS/TLS 경로를 만들고, 명시적으로 빈 값을 설정하면 no-domain fallback으로 돌아갑니다.

| 항목 | 현재 상태 | 가격과 영향 |
| --- | --- | --- |
| Cloud Map 프라이빗 hosted zone | 기본 환경과 함께 생성 | 월 $0.50. 프라이빗 zone DNS query에는 Route 53 query 요금이 추가되지 않음 |
| `pharm-note.com` 퍼블릭 hosted zone | `Z04499632K1VT0S8NJYB3`으로 활성화. Terraform은 `route53_zone_id`로 재사용 | 최초 25개까지 zone당 월 $0.50, 연 $6. 생성 후 12시간이 지나면 일할 계산하지 않음 |
| 기존 퍼블릭 hosted zone | `route53_zone_id`를 설정하면 재사용 | 스택의 한계 비용은 $0. 전용 zone이면 기존 계정 비용을 배분 |
| 퍼블릭 표준 DNS query | 도메인 활성 상태 | 최초 10억 건은 100만 건당 $0.40. API Gateway와 CloudFront로 향하는 일치 alias A/AAAA query는 무료이고, 일치하지 않는 record type과 non-alias record는 과금 |
| zone 하나의 record가 10,000개 초과 | 현재 예상하지 않음 | 초과 record 하나당 월 $0.0015 |
| Route 53 Domains `.com` 등록/갱신 | 등록 완료, auto-renew 활성화. Lifecycle은 Terraform 외부에서 관리 | 2026-08-23 live API 기준 등록과 갱신 모두 세전 연 $16. 환불 불가 |
| `dapharm.pharm-note.com` Amplify hostname | 구성 및 로컬 테스트 완료. 아직 apply 또는 실환경 DNS 확인 전 | 별도 등록비, hosted-zone 고정비, Amplify association 고정비, non-exportable ACM certificate 고정비 $0. 일반 Amplify transfer와 Route 53 사용량 규칙은 유지 |
| `api.pharm-note.com` subdomain과 API Gateway custom domain | 활성화 및 사용 가능 | 별도 등록비, hosted-zone 고정비, custom-domain 고정비 $0. 기존 API Gateway request, log, transfer, public-zone 요금은 유지 |
| `us-east-1`의 프론트엔드 ACM 인증서 | 현재 `pharm-note.com`용으로 발급 완료. 구성된 교체 인증서는 정확한 `dapharm.pharm-note.com` SAN을 추가 | Amplify에서 쓰는 non-exportable public certificate는 $0 |
| 서울 리전의 API ACM 인증서 | `api.pharm-note.com`용 발급 완료 | API Gateway에서 쓰는 non-exportable public certificate는 $0 |
| 향후 exportable ACM 인증서 사용 시 | 현재 미설정 | 발급과 갱신 시 일반 FQDN당 $7, wildcard당 $79 |
| ACM Private CA/private certificate | 현재 미설정 | 비용은 $0이 아님. 활성화 전에 CA 운영비와 인증서 비용을 추가 |

Route 53 Domains 등록, Route 53 DNS hosting, ACM certificate는 서로 다른 상품입니다. Route 53 등록은 hosted zone을 자동으로 만들고 위임하므로, 최종 Terraform plan은 새 zone을 만들지 않고 이 zone을 재사용해야 합니다. ACM 자동 갱신을 위해 DNS validation record는 유지되며, validation이 실패하거나 대기 중이어도 hosted zone과 등록 비용은 계속 발생합니다.

### 직접 고정비가 없는 리소스

현재 설계에서 다음 Terraform 리소스에는 독립적인 월 고정비가 없습니다. VPC, subnet, route table, internet gateway, security group, IAM user/group/role/policy, browser 기반 AWS local login, GitHub OIDC provider, 태스크가 실행되지 않는 ECS cluster/service/task definition, 비어 있는 ECR repository metadata, 사용하지 않는 API Gateway/API mapping, ACM DNS validation resource, 저장·전송이 없는 Amplify app/branch metadata, DB subnet group, EFS mount target/access point.

“직접 고정비가 없음”은 “비용을 만들 수 없음”이 아닙니다. 이 리소스가 과금 서비스로 트래픽을 보내거나 유료 용량 생성을 허용할 수 있습니다.

ECS Exec과 Systems Manager 포트 포워딩 control path에는 별도의 ECS orchestration 요금이 없습니다. 쓰기 가능한 tunnel sidecar는 기존 0.5-vCPU/1-GiB task 할당 안에서 실행되므로 이미 실행 중인 task를 통과하는 터널은 새 provisioned resource나 task-level capacity 비용을 추가하지 않습니다. `scripts/rds-tunnel.sh --start-service`가 desired count를 `0`에서 `1`로 올리면 해당 task의 실행 시간 동안 기존 Fargate vCPU/memory와 public IPv4 단가가 적용되고 Fargate 최소 과금 시간 1분이 적용됩니다. 세션이 끝나면 script가 이전 desired count를 복원합니다. 이 터널은 bastion, NAT Gateway, Client VPN endpoint, public RDS 주소를 만들지 않습니다.

## 포함하지 않은 비용

- 부가세, 환전 스프레드, AWS 크레딧, 프로모션 Free Tier, Savings Plans, Reserved Instances, 기업 할인
- Expo EAS, Apple Developer, Google Play, GitHub Actions, `@pharm-note.com` mailbox hosting, AWS 외 모니터링, 사용자 단말
- 장애 대응 중 만든 snapshot, restore, data export, 리전 간 복제, support plan, 수동 생성 리소스
- 실제 청구 사용량. 배포 후 Cost Explorer 또는 Cost and Usage Report로 확인해야 함

### 초대 이메일 사용량

SES domain identity, 2048-bit Easy DKIM, custom MAIL FROM 설정, IAM policy, Route 53 인증 record는 월 고정 resource 비용을 추가하지 않습니다. 초대 전달은 사용량 기반이며 이메일 사용량 전 idle $23.27 또는 task 1개 $47.74 인프라 시나리오를 바꾸지 않습니다.

2026-08-28에 확인한 AWS 가격에서 SES Essentials 최초 1천만 email 구간은 **email 1,000건당 $0.16**, SES à-la-carte outbound 전달은 **email 1,000건당 $0.10**이고 attachment data는 **GB당 $0.12**입니다. PharmNote 초대에는 attachment가 구성되어 있지 않습니다. 따라서 월 공식은 `수신자 수 / 1,000 × 선택한 SES plan 단가`이며, 초대 1,000건은 세금, credit, data-transfer 비용 전에 Essentials $0.16 또는 à la carte $0.10으로 추정합니다. Terraform은 SES billing plan을 선택하지 않으므로 두 추정치 중 하나를 관측 청구액으로 간주하지 말고 apply 후 계정/리전 plan과 발송 access를 확인해야 합니다.

## 필수 갱신 절차

과금 리소스, 리전, 용량, 보존 기간, 스케일링 규칙, 배포 수, 도메인, 인증서 유형, 스토리지 클래스, 백업 정책, 로그 발생 방식, 데이터 경로를 바꾸는 모든 PR은 이 한국어 원장과 [영문 원장](README.md)을 같은 커밋에서 갱신해야 합니다.

1. 적용일, Terraform 기준 커밋, 리전, 값의 성격(`Configured`, `Observed`, `Estimated`, `Invoiced`)을 기록합니다.
2. Terraform plan과 런타임 소유 값을 함께 확인합니다. 최소한 RDS class/topology/storage/version, ECS desired/running count와 task CPU/memory, public IP, EFS byte/storage class/backup, ECR byte, Amplify byte/transfer/build, 로그 수집·저장량, request count, hosted zone/domain, certificate, S3 version, KMS 순환 횟수를 확인합니다.
3. 영향을 받는 모든 단가를 AWS Price List API 또는 아래 공식 가격 페이지에서 다시 조회합니다. 표를 유지하려고 오래된 단가를 남기면 안 됩니다.
4. 기준 시나리오, 24시간 실행 시나리오, 증감액, 연간·일회성 비용, 세금 제외 여부를 다시 계산하고 가정을 적습니다.
5. 아래 변경 이력에 새 행을 추가합니다. Apply했다면 적용 후 관측값을 기록하고, 월 청구가 마감되면 추정치를 덮어쓰지 말고 Cost Explorer/CUR 대사 행을 별도로 추가합니다.
6. 한국어와 영어 문서의 수치를 같게 유지합니다. 링크와 공식을 검토한 뒤 저장소 검증 명령을 실행합니다.

읽기 전용 가격 갱신 명령 예시는 다음과 같습니다.

```bash
# 선택한 TLD의 Route 53 registrar 단가.
aws route53domains list-prices --region us-east-1 --tld com

# 서울 리전 PostgreSQL 온디맨드 SKU 예시.
aws pricing get-products --region us-east-1 \
  --service-code AmazonRDS \
  --filters \
    Type=TERM_MATCH,Field=location,Value='Asia Pacific (Seoul)' \
    Type=TERM_MATCH,Field=databaseEngine,Value=PostgreSQL \
    Type=TERM_MATCH,Field=deploymentOption,Value='Single-AZ' \
    Type=TERM_MATCH,Field=instanceType,Value=db.t4g.micro

# 계정 전체 비용 대사. 마감된 월 경계를 사용하고 결과는 커밋하지 않습니다.
aws ce get-cost-and-usage \
  --time-period Start=YYYY-MM-01,End=YYYY-MM-01 \
  --granularity MONTHLY \
  --metrics UnblendedCost AmortizedCost \
  --group-by Type=DIMENSION,Key=SERVICE
```

## 변경 이력

새 아키텍처를 표현하려고 기존 행을 수정하면 안 됩니다. 새 행을 추가하고 커밋 또는 PR을 연결합니다.

| 적용일 | 근거 상태 | 변경 | 월 추정액 또는 관측 청구액 | 연간/일회성 비용 | 근거 |
| --- | --- | --- | ---: | ---: | --- |
| 2026-08-13 | 구성 확인 및 읽기 전용 관측 | 커밋된 Terraform의 최초 원장. 조사한 AWS CLI 컨텍스트에서 PharmNote 실제 리소스를 찾지 못함 | 정확한 청구액은 확인 불가. 적용 후 idle $22.77, 태스크 1개 24시간 실행 시 사용량 제외 $47.24 | 현재 없음 | Terraform `69094e2`, 2026-08-13 AWS Price List API 확인. Cost Explorer 미조회 |
| 2026-08-17 | 구성 확인 및 읽기 전용 관측 | ECS Exec/Systems Manager private RDS 터널 추가. 올바른 profile에서 live RDS와 실행 중인 ECS task 1개 관측 | 별도 터널 고정비 없음. Task를 시작해야 할 때만 기존 Fargate/public IPv4 실행 시간 단가 적용 | 없음 | `feat/rds-session-tunnel-infrastructure`, `feat/rds-session-tunnel-cli`; 2026-08-17 AWS ECS, Fargate, Systems Manager 가격 확인. Cost Explorer 미조회 |
| 2026-08-17 | 구성 수정 | AWS가 read-only backend container의 ECS Exec을 지원하지 않아 쓰기 가능한 non-essential sidecar로 분리 | 새 task capacity나 고정비 없음. Sidecar는 기존 Fargate 할당 공유 | 없음 | `fix/rds-tunnel-sidecar`, `fix/rds-tunnel-task-target`; Cost Explorer 미조회 |
| 2026-08-17 | 접근 제어 구성 | Browser 기반 AWS CLI 임시 credential을 사용하는 MFA 강제 전용 IAM tunnel operator 추가 | IAM identity, policy, MFA 강제, AWS local login의 직접 고정비 없음 | 없음 | `feat/rds-tunnel-operator-iam`, `docs/rds-tunnel-teammate-onboarding`; Cost Explorer 미조회 |
| 2026-08-23 | 대체된 계획 및 읽기 전용 관측 | Amplify apex와 API Gateway에 `pharmnote.kr`을 구성하려던 계획. Merge 전에 `pharm-note.com`으로 대체했고 AWS apply 없음 | 퍼블릭 zone 월 $0.50을 추가할 계획이었음 | Gabia `.kr` 갱신과 Route 53 DNS 비용이 필요했음 | `a66a9ad`; PR #50에서 대체 |
| 2026-08-23 | 계획 및 읽기 전용 관측 | Amplify apex에 `pharm-note.com`, API Gateway에 `api.pharm-note.com` 구성. 등록과 AWS apply 없음. 등록 전 plan은 add 13, change 1, destroy 1이며 apply 전에 등록 생성 zone ID로 다시 생성해야 함 | 퍼블릭 zone이 월 $0.50 추가: idle $23.27 또는 태스크 1개 24시간 실행 $47.74, 사용량 제외 | Route 53 `.com` 등록 세전 연 $16 + hosted zone 세전 연 $6. ACM과 API subdomain 고정비 $0 | PR #50; 2026-08-23 Route 53 Domains·Route 53 DNS·ACM 가격 확인. Cost Explorer 미조회 |
| 2026-08-23 | 적용 및 실환경 관측 | `pharm-note.com` 등록, hosted zone `Z04499632K1VT0S8NJYB3` 재사용, DNS/TLS와 custom domain 적용 후 backend revision `46` 및 custom API frontend build 배포. Mail record 없음 | 현재 태스크 1개 시나리오는 traffic, log, storage 증가, 세금, credit 전 **월 $47.74** 유지 | 등록/갱신 연 $16 + hosted zone 연 $6. ACM과 `api` subdomain 고정비 $0 | Infrastructure run 32608910465, backend run 32609142704, frontend run 32609652902. Apply 후 plan 변경 없음. Cost Explorer 미조회 |
| 2026-08-23 | 구성 및 로컬 테스트 완료. 미적용 | 기존 Amplify `main` association, 프론트엔드 certificate SAN/validation, output, 두 CORS 계층에 `dapharm.pharm-note.com` 추가. Apex와 내부 `demo` workspace 호환성 유지 | 고정비 증감 없음. 사용량 전 idle 월 $23.27 또는 태스크 1개 24시간 실행 월 $47.74 유지 | 신규 등록이나 hosted zone 없음. Non-exportable ACM SAN과 Amplify hostname 고정비 $0 | `feat/dapharm-web-domain`, `test/dapharm-web-domain`; prototype Terraform test 4개 통과. Apply 전 DNS 없음. Cost Explorer 미조회 |
| 2026-08-28 | 구성 및 로컬 테스트 완료. 미적용 | SES 초대 identity, Easy DKIM, custom MAIL FROM MX/SPF, DMARC, 정확한 identity의 task-role 발송 permission, 조건부 ECS email 설정 추가 | 고정비 증감 없음. Outbound 사용량은 Essentials 1,000건당 $0.16 또는 à la carte 1,000건당 $0.10, attachment data GB당 $0.12. 초대에는 attachment 미구성 | 없음 | QA-18 email platform stack; 2026-08-28 공식 SES 가격 확인; prototype Terraform test 4개 통과. Plan/apply, SES 인증, 전달, Cost Explorer 조회 없음 |
| `YYYY-MM-DD` | `Estimated / Observed / Invoiced` | `예: RDS db.t4g.micro → db.t4g.small` | `기존 → 변경; 증감액` | `등록, 갱신, 발급, 이전 또는 없음` | `커밋/PR + 가격 조회일 + 실제 청구라면 청구 기간` |

## AWS 공식 가격 출처

- [AWS Price List Query API](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/using-price-list-query-api.html)
- [RDS for PostgreSQL 요금](https://aws.amazon.com/rds/postgresql/pricing/)
- [AWS Fargate 요금](https://aws.amazon.com/fargate/pricing/)
- [AWS Systems Manager 요금](https://aws.amazon.com/systems-manager/pricing/)
- [Amazon VPC 요금](https://aws.amazon.com/vpc/pricing/)
- [API Gateway 요금](https://aws.amazon.com/api-gateway/pricing/)
- [AWS Cloud Map 요금](https://aws.amazon.com/cloud-map/pricing/)
- [EFS 요금](https://aws.amazon.com/efs/pricing/), [AWS Backup 요금](https://aws.amazon.com/backup/pricing/)
- [Amplify 요금](https://aws.amazon.com/amplify/pricing/)
- [ECR 요금](https://aws.amazon.com/ecr/pricing/)
- [CloudWatch 요금](https://aws.amazon.com/cloudwatch/pricing/)
- [Secrets Manager 요금](https://aws.amazon.com/secrets-manager/pricing/)
- [KMS 요금](https://aws.amazon.com/kms/pricing/)
- [S3 요금](https://aws.amazon.com/s3/pricing/)
- [Route 53 요금](https://aws.amazon.com/route53/pricing/)
- [Route 53 도메인 등록](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/domain-register.html)
- [Route 53 등록 지원 TLD](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/registrar-tld-list.html)
- [ACM 요금](https://aws.amazon.com/certificate-manager/pricing/)
- [Amazon SES 요금](https://aws.amazon.com/ses/pricing/)
- [Gabia 도메인 가격 및 `.kr` 정책](https://domain.gabia.com/regist/regist_domain.php)

## 선택적 UAT 사용 비용

2026-09-22 수명 주기 구현은 백엔드 롤백 이미지 보관을 보호하기 위해 최근 5개 버전의 별도 운영 ECR 저장소를 추가한다. 저장소 정액 구독료는 없고 이미지 저장량으로 과금한다. 같은 날짜에 공식 [ECR 요금 페이지](https://aws.amazon.com/ecr/pricing/)를 재확인했다. GB·월당 USD 0.10이며 동일 리전 Fargate 가져오기 전송료는 없다. 서로 다른 100 MB 이미지 5개는 공유 계층 절감 전 월 약 USD 0.05이다. 이는 압축 이미지 저장량 실측이 아닌 예시다. 일회성 0.5 vCPU/1 GiB 운영 태스크와 main 마이그레이션은 실행 시간에만 컴퓨팅·IPv4 사용료가 발생하며 기존 UAT 시간당 추정 요금으로 10분 실행 시 태스크당 약 USD 0.00557이다. 검증 매니페스트, KMS 요청, 용량 지표 API 호출, 일회성 일정은 기존 리소스의 종량제 사용량을 추가한다. 고정 용량 서비스나 키는 새로 구매하지 않는다. 배포 후 실제 이미지 바이트와 실행 시간을 기록한다.

| 변경일 | 추가 동작 | 비용 영향 |
| --- | --- | --- |
| 2026-09-22 | 시간 제한 복제·마이그레이션 작업, 운영 이미지 5개 버전, 매니페스트와 복구·종료 일정 | 컴퓨팅·IPv4·저장·요청 종량제만 추가, RDS 용량과 상시 태스크 수 유지 |

UAT는 RDS, NAT Gateway, 로드 밸런서, 호스팅 영역, 고객 관리 KMS 키, Secrets Manager 보안 암호, 전용 VPC Link를 추가하지 않는다. 기존 RDS의 CPU·메모리·저장 공간을 복제 데이터베이스와 공유한다. Standard SSM과 AWS 관리 암호화를 사용하여 보안 암호·키의 추가 고정 비용을 피한다. 정지한 UAT ECS 서비스에는 태스크·공인 IPv4 실행 시간 비용이 없다. 테스트 중 0.5 vCPU + 1 GiB + 공인 IPv4 1개의 서울 리전 예상 비용은 2026-09-22 계획 시점 기준 시간당 약 USD 0.03339, 40시간 약 USD 1.34이다. 요청·로그·저장·백업·전송·빌드 사용량은 별도다. UAT 로그는 7일 보관하며 복제 데이터·서명·롤백 세대는 공유 저장 공간과 백업 사용량을 늘린다. 실행 전에 영속적인 일회성 자동 종료 일정을 검증해야 한다. 하위 도메인 사용만으로 청구액이 동일하게 유지되는 것은 아니다.


2026-09-22 14:29 UTC 실측: 비공개 RDS는 1개이며 할당 용량은 20 GiB 그대로다. 활성 UAT DB는 20,682,431바이트, 격리 후보 DB는 20,649,663바이트다. 운영 도구 이미지 5개 명세의 합계는 318,228,479바이트이며, 공유 계층 때문에 실제 과금 저장량과 같지는 않다. EFS 서명, 로그, 빌드, 일시 실행 작업 및 요청은 사용량 과금 대상이다. Cost Explorer를 조회하지 않았으므로 최종 청구액을 단정하지 않는다. [실측 기록](../../implementations/uat-platform/evidence/shared-resources.json)을 참고한다.

ECS에 보존된 최근 종료 운영 작업 7개의 실행 시간 합계는 850.078초이며 관측 구간은 KST 22:41:58–23:29:25다. 이는 일부 작업의 실행 시간으로 전체 과금 시간 합계가 아니며, 앱 및 마이그레이션 사용량은 별도다.


## 선택적 SMTP 준비 — 2026-09-29

SMTP 경로는 기존 AWS 관리 `aws/ssm` key를 사용하는 operator-created **Standard SecureString** parameter 2개를 참조한다. 2026-09-29에 다시 확인한 [Systems Manager 가격](https://aws.amazon.com/systems-manager/pricing/)에서 Standard parameter와 standard-throughput interaction은 추가 요금이 없다. Secret별 구독료나 customer-managed-key 월 요금이 추가되지 않는다. SecureString 암호화/복호화에는 KMS request 요금이 발생할 수 있으며 기존 compute, logging, network 사용량도 계속 과금 대상이다. [SecureString 암호화](https://docs.aws.amazon.com/systems-manager/latest/userguide/secure-string-parameter-kms-encryption.html)를 참고한다. Higher-throughput이나 Advanced tier는 요청하지 않는다.

소유자는 기존 Gmail 계정과 월 최대 100건 초대를 선택했다. 이번 준비는 mailbox나 provider 구독을 구매하지 않는다. Provider 약관/한도는 외부 경계이고 발송량은 실제 측정값이 아닌 운영 추정이다. SMTP 발송에는 SES outbound-message 요금이 없으며 유지하는 SES identity/DNS와 전환용 IAM은 새 고정 resource 비용을 추가하지 않는다. SNS, Secrets Manager secret, customer-managed key, RDS, NAT, task capacity 또는 상시 service를 추가하지 않는다. 비공개 주소/비밀번호는 Git 밖에 둔다. 실제 구성을 바꾸지 않았으므로 새 관측 요금을 주장하지 않으며 Cost Explorer도 조회하지 않았다.

| 변경일 | 증거 상태 | 추가 동작 | 비용 영향 |
| --- | --- | --- | --- |
| 2026-09-29 | 구성 및 로컬 검증 완료, 미적용 | 선택적 SMTP, 정확한 Standard SecureString reference 2개, 선택 TLS egress, 전환까지 SES 권한 유지 | 새 AWS 고정비나 구매 mailbox 요금 없음. 기존/request/network 사용량은 계속 과금 대상. 실제 청구액 주장 없음. [Feature PR #93](https://github.com/ysbc1247/pharmacy_infrastructure/pull/93), 공식 SSM 가격 2026-09-29 확인 |


### SMTP 인프라 적용 — 2026-09-29 15:13 KST

사용자가 Standard SecureString 값 2개를 등록하고 기존 계정의 SMTP 경로를 승인했다. [Apply 36529869791](https://github.com/ysbc1247/pharmacy_infrastructure/actions/runs/36529869791)은 새 main task template, 정확한 parameter-read IAM policy, TCP 587 egress를 등록했다. 상시 capacity, 유료 mailbox 구독, Secrets Manager resource 또는 customer-managed key는 추가하지 않았다. 기존 service revision 85는 정상 task 1개를 유지했으며, 이 시점에는 backend SMTP rollout과 production 전달이 아직 대기 중이었다. 위 Standard SSM/추가 고정비 없음 가정은 유지되지만 암호화 request, network, compute, log 사용량은 계속 과금 대상이다. Billing export를 조회하지 않았고 정확한 청구액을 주장하지 않는다.

| 변경일 | 증거 상태 | 추가 동작 | 비용 영향 |
| --- | --- | --- | --- |
| 2026-09-29 15:13 KST | 적용 완료, template 준비 확인, runtime 반영 대기 | Operator가 등록한 Standard SecureString 2개, 정확한 IAM 조회 권한과 SMTP egress, 기존 service 유지 | 추가 고정 capacity/구독 없음. Request와 기존 사용량은 계속 과금 대상. Infrastructure main `26c1af6b`, apply 36529869791. |


2026-09-29 15:40 KST 기준 [backend deployment 36531485669](https://github.com/ysbc1247/pharmacy_backend/actions/runs/36531485669)가 SMTP를 정상 revision 87에 반영했고 desired/running count는 1/1이다. 승인 범위의 production 초대 수신/활성화도 통과했다. 실제 초대는 로컬 1건과 production 1건, 총 2건을 발송했다. 상시 capacity나 provider 구독은 추가하지 않았으며 SES 권한을 제거하는 추가 인프라 apply도 없었다. 기존 사용량 과금은 유지되며 billing을 조회하지 않아 청구 금액은 알 수 없다.

## Main/UAT 동일 task 용량 — 2026-10-10

소유자는 기존 main Fargate task 안에서 두 애플리케이션 프로세스를 실행하고 메모리 및 재시작 위험을 공유하기로 결정했다. 2026-10-10 AWS Price List API로 재확인한 서울 Linux/x86 단가는 **$0.04656/vCPU-hour** (`APN2-Fargate-vCPU-Hours:perCPU`)와 **$0.00511/GB-hour** (`APN2-Fargate-GB-Hours`)이며 2026-07-01부터 유효하다. Task는 기존 0.5 vCPU와 1 GiB를 유지하므로 **$0.02839/hour**로 동일하다. [Fargate 요금](https://aws.amazon.com/fargate/pricing/)은 컨테이너 수가 아닌 요청한 task 용량과 실행 시간을 기준으로 산정한다.

Main의 실행 task/public IPv4는 하나, 별도 UAT service 실행 수는 0이다. Gateway는 같은 용량 안의 작은 컨테이너이며 새 task, 로드 밸런서, NAT 또는 고정비 서비스가 아니다. 배포 최대 비율 100%로 전환 중 두 번째 task를 추가하지 않는 대신 일시 중단을 허용한다. 기존 RDS/스토리지/도메인/key/secret 구독은 유지한다. Task 하나인 기준 구성 대비 상시 compute/IPv4 용량의 추가 비용은 **$0**이며 종전 별도 UAT task 실행 비용도 없어진다. API 요청, 로그, 스토리지, 암호화와 전송은 사용량에 따라 과금하므로 전체 청구액이 정확히 같다고 보장하지 않는다.

| 변경일 | 증거 상태 | 추가 동작 | 비용 영향 |
| --- | --- | --- | --- |
| 2026-10-10 | 구성/로컬 검증, 실제 배포 증거는 shared-task 런북에 기록 | 512 CPU/1024 MiB task 하나에 main/UAT/gateway, 별도 UAT 0, 배포 비율 0/100 | 추가 상시 compute/IP 또는 고정비 리소스 없음. 사용량 과금 유지. 청구서 조회 없음. |

## 동일 task 메모리 증설 — 2026-10-11

UAT 컨테이너의 메모리 초과로 두 API가 함께 재시작된 뒤, 소유자는 동일 task의 메모리만 1 GiB에서 2 GiB로 늘리는 것을 승인했다. CPU는 0.5 vCPU, 실행 task/public IPv4는 각각 하나, 별도 UAT 실행 수는 0을 유지한다. Main/UAT 컨테이너 제한은 560/400 MiB에서 960/896 MiB로 늘리고 heap 상한은 224/128 MiB로 유지한다. 기존 main-only, 별도 UAT, operator와 migration task의 용량은 바꾸지 않는다.

2026-10-11 AWS Price List API로 재확인한 `ap-northeast-2` Linux/x86 On-Demand 단가는 $0.04656/vCPU-hour (`APN2-Fargate-vCPU-Hours:perCPU`)와 $0.00511/GB-hour (`APN2-Fargate-GB-Hours`)이며, 2026-07-01부터 유효하다. [AWS Fargate 요금](https://aws.amazon.com/fargate/pricing/)은 요청한 task 용량과 실행 시간을 기준으로 산정한다.

| 항목 | 계산식 | USD 추정액 |
| --- | --- | ---: |
| 이전 동일 task compute, 730시간 | `(0.5 * 0.04656 + 1 * 0.00511) * 730` | 20.72 |
| 승인된 동일 task compute, 730시간 | `(0.5 * 0.04656 + 2 * 0.00511) * 730` | 24.46 |
| 추가 메모리, 730시간 | `1 * 0.00511 * 730` | **3.73** |
| 추가 메모리, 30일 / 31일 | `0.00511 * 720 / 744` | 3.68 / 3.80 |

증가액은 반올림 전 값으로 계산한다(24.455 - 20.7247 = 3.7303). 공인 IPv4는 730시간당 $3.65이며 데이터베이스, 스토리지 구성, 네트워크, 도메인과 task 수는 그대로다. 이 값은 세금, 크레딧, 할인과 가변 트래픽·로그·스토리지 비용을 제외한 구성상 증가액이다. 청구서나 계정 전체 billing export는 조회하지 않았다. 배포 최대 비율은 100%이므로 task 교체 중 두 API의 일시 중단은 유지된다.

| 변경일 | 증거 상태 | 용량 변경 | 비용 영향 |
| --- | --- | --- | --- |
| 2026-10-11 | 소유자 승인, 구성 검증 완료, 실제 배포 증거는 shared-task 런북에 기록 | 동일 task 512 CPU/1024에서 2048 MiB로, main/UAT 960/896 MiB, task/IP 각각 하나 | 세전 +$0.00511/hour, 730시간당 +$3.73, 새 고정비 리소스 없음 |

### 2026-10-11 — UAT retirement

2026-10-11: 소유자 요청으로 UAT 운영 종료. 메인 전용 용량은 0.5 vCPU/2 GiB 유지. 검증한 CPU·메모리 단가와 월 컴퓨팅 추정액 $24.455는 동일하며 데이터·저장 공간 삭제나 태스크·IP 추가는 없다. 적용 및 런타임 결과는 운영 종료 문서에 별도 기록한다.
