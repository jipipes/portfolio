#!/usr/bin/env bash
# 사용법: 포트폴리오 저장소 루트(/workspaces/portfolio)에서 `bash apply_portfolio_pages.sh`
set -e
if [ ! -f _config.yml ]; then echo "저장소 루트에서 실행해 주세요 (_config.yml 없음)"; exit 1; fi
git rm -r -q --ignore-unmatch projects assets/style.css
cat > _config.yml <<'EOF_MD'
title: Portfolio
description: 정수진의 인프라 시스템 엔지니어 포트폴리오
url: "https://jipipes.github.io"
baseurl: "/portfolio"
lang: ko
markdown: kramdown
kramdown:
  input: GFM
  hard_wrap: false
# 홈 화면 프로필 사진: true로 바꾸면 사진이 나옵니다
show_photo: false
collections:
  projects:
    output: true
    permalink: /projects/:name/
  troubleshooting:
    output: true
    permalink: /troubleshooting/:name/
exclude:
  - README.md
  - Gemfile
  - Gemfile.lock
  - vendor
EOF_MD
cat > projects.md <<'EOF_MD'
---
layout: page
permalink: /projects/
title: 프로젝트
description: 두 프로젝트를 요약부터 회고까지 같은 순서로 정리
---
{% assign items = site.projects | sort: "order" %}
{% include cards.html items=items cls="big" %}
EOF_MD
cat > troubleshooting.md <<'EOF_MD'
---
layout: page
permalink: /troubleshooting/
title: 트러블슈팅
description: 원인을 찾아 해결한 다섯 가지 사례
---
{% assign items = site.troubleshooting | sort: "order" %}
{% include cards.html items=items %}
EOF_MD
mkdir -p _projects
cat > _projects/fanding-data-infra.md <<'EOF_MD'
---
layout: page
order: 1
title: 데이터 파이프라인 전용 실행 환경 구축
description: EKS에 만든 데이터 전용 실행 환경. 브론즈부터 골드까지 운영 중
image: data-infra.svg
keywords: Dagster | EKS | Pulumi | Flux | S3
---
## 한눈에 보기

- **문제** 실행이 단계별 스케줄이나 사람의 수동 실행에 의존했고 앞 단계가 실패해도 뒤 단계가 그대로 돌았습니다. 누군가 쿼리를 해 봐야 문제를 알 수 있었고 공용 작업 환경의 메모리 초과로 정기 실행이 실패하기도 했습니다.
- **한 일** 기존 EKS 안에 데이터 전용 실행 환경을 설계하고 구축했습니다. 구성은 코드로 정의해 PR로 배포합니다.
- **결과** 브론즈, 실버, 골드 단계가 운영 환경에서 돌고 있습니다. 실패, 누락, 지연, 정체를 구분하는 감시 센서는 dev에서 일부러 낸 실패를 약 70초 만에 감지했습니다.
- **내 역할** 요구사항 정리, 설계, 코드와 변경 PR 작성
- **용어** 브론즈는 원본 적재, 실버는 정제와 검사를 거친 데이터, 골드는 서비스에서 바로 쓰는 데이터입니다.

## 1. 프로젝트 요약

| 항목 | 내용 |
| --- | --- |
| 기간 | 2026.09 ~ 2026.12 (방향 조사부터 운영 반영까지) |
| 소속 | 팬딩 AI&DATA팀 |
| 담당 | 요구사항 정리, 설계, 코드와 변경 PR 작성 |
| 구성 | Dagster, Kubernetes Job, S3(Parquet), DuckDB, PostgreSQL |
| 도구 | Pulumi, Helm, Kustomize, GitHub Actions, Flux, Grafana |
| 상태 | 브론즈, 실버, 골드 단계 운영 중. 골드 서빙 DB는 RDS 이전 진행 중 |

기존 데이터 작업은 공용 작업 실행 환경의 자원과 스케줄을 함께 썼습니다. 이 구조에서 세 가지 문제가 있었습니다.

- 정기 실행의 메모리 초과 실패
- 설정 변경마다 필요한 DevOps 요청
- 의존 관계와 백필과 알림 코드를 작업마다 따로 유지

그래서 목표를 아래 세 가지로 잡았습니다.

- 독립된 데이터 워크로드 운영
- 재현 가능한 코드 기반 구성
- 실행 상태의 가시성과 안정성

## 2. 아키텍처

<figure><img src="{{ '/assets/img/data-infra.svg' | relative_url }}" alt="데이터 인프라 구조도"><figcaption>실선은 데이터 흐름, 점선은 실행 제어와 알림</figcaption></figure>

데이터는 다섯 단계로 흐릅니다.

1. 서비스 운영 DB를 직접 읽지 않고 분석용 DB의 일일 스냅샷을 읽기 전용으로 조회합니다.
2. 브론즈 적재 Job이 원천 데이터를 하루 단위로 S3 `raw/`에 Parquet으로 저장합니다.
3. 실버 변환 Job이 DuckDB로 정제하고 필수 검사를 거쳐 `processed/`에 저장합니다.
4. 검증을 통과한 데이터를 골드 제공 DB(PostgreSQL)에 적재합니다.
5. 대시보드가 골드 제공 DB를 조회합니다.

### 실행 흐름

Job은 Dagster가 EKS의 데이터 전용 노드에서 실행합니다. 사용자 요청과 스케줄, 센서가 실행을 만들면 대기열에 쌓입니다. daemon이 동시 실행 조건을 확인한 뒤 Run마다 Job과 Pod를 하나씩 띄웁니다.

<figure><img src="{{ '/assets/img/dagster-run-flow.svg' | relative_url }}" alt="Dagster 실행 흐름"></figure>

### 오케스트레이터 선택

가장 풀고 싶던 문제는 실패를 쿼리로 확인해야 알 수 있다는 점이었습니다. Airflow는 현재 데이터 규모에 비해 과하다는 피드백을 받아 가벼운 오케스트레이터를 찾았습니다. Prefect, Dagster, Argo Workflows, Kubernetes CronJob을 비교해 Dagster를 골랐습니다.

- 기존의 테이블별, 날짜별 상태 관리를 그대로 쓸 수 있음
- 별도 개발 없이 운영 기능을 제공. 실행 이력 화면, 날짜별 재처리, 표에 붙이는 데이터 검사를 기본으로 지원하며 Prefect는 백필과 검사를 직접 구현해야 했음
- 전사가 개발 중인 AWS 환경에 맞출 수 있음
- 비용이 현재보다 크게 늘지 않음

기존 스크립트를 자산 단위로 다시 정의해야 하는 이관 부담은 있었습니다.

### 구성 선택 이유

| 선택 | 이유 |
| --- | --- |
| 기존 EKS의 데이터 전용 노드 | DevOps 표준과 맞추기 위해. 상주 ECS의 비용과 Dagster와 AWS Batch 연동 제약도 고려 |
| 비교한 후보 | Airflow, APScheduler, AWS Batch와 EventBridge, Prefect, Argo Workflows, Kubernetes CronJob, ECS, Lambda |
| 탈락 사유(일부) | Lambda는 15분 실행 제한, Airflow는 운영 부담이 상대적으로 큼 |

실행 방식은 로컬 Airflow에서 시작해 상주 서버의 APScheduler, AWS Batch와 Fargate Spot을 거쳐 EKS로 바뀌었습니다.

## 3. 인프라 구축

- AWS 자원(S3, ECR, IAM): Pulumi 코드로 정의
- 환경별 배포 구성: Helm 값과 Kustomize overlay로 dev와 main 분리
- Pod 권한은 IAM Pod Identity, 비밀 값은 Secrets Manager
- 컨테이너: non-root 실행으로 전환하고 CI의 권한 오류(root 소유 폴더에 쓰기 불가) 수정

클러스터는 기존 EKS를 그대로 썼습니다. 이 프로젝트에서 정의한 범위는 데이터 워크로드의 배포 구성입니다.

## 4. CI/CD와 운영 자동화

<figure><img src="{{ '/assets/img/gitops.svg' | relative_url }}" alt="이미지 게시와 배포 흐름"></figure>

PR이 dev나 main에 머지되면 GitHub Actions가 이미지를 빌드해 ECR에 올립니다. Flux가 새 태그를 감지해 manifest 저장소에 커밋하고 EKS의 워크로드를 새 이미지로 바꿉니다. Actions는 클러스터에 직접 배포하지 않습니다.

- 베이스 이미지는 digest로 고정
- 게시 전에 Dagster 정의를 실제로 로딩하는 검증 단계 추가
- 인프라와 배포 변경 절차, dev에서 main으로의 승격 규칙, 인프라 요청 방법을 문서로 정리

처음에는 모듈 import만 확인했습니다. 지연 로딩 때문에 깨진 정의를 놓칠 수 있다는 리뷰를 받고 정의 검증 명령으로 바꿨습니다. 전체 과정은 [데이터 실행 환경의 코드화와 Git 배포]({{ '/troubleshooting/gitops/' | relative_url }})에 있습니다.

## 5. 모니터링과 백업

| 계층 | 내용 |
| --- | --- |
| 감시 센서 | 실행 실패, 검사 실패, 누락, 완료 지연, 정체를 구분해 Slack 알림 |
| 재시도 | 일시 오류(네트워크, 5xx)는 10, 20, 40, 80초 간격으로 최대 5회 시도 |
| 실행 기록 | Run별 최대 메모리 사용량과 처리 시간을 남기고 브론즈 Job에는 최대 실행 시간 1시간을 둠 |
| 조회 | 조회 전용 DB 역할과 로컬 Grafana로 팀원이 같은 운영 화면 확인 |

센서와 조회 방식은 [누락과 정체까지 잡아내는 감시 센서]({{ '/troubleshooting/alerting/' | relative_url }})와 [쓰기 권한 없는 운영 화면 공유]({{ '/troubleshooting/readonly-grafana/' | relative_url }})에 정리했습니다. 백업과 복구 목표(RPO와 RTO)는 아직 정의하지 않았습니다.

## 6. 트러블슈팅

### 6.1 자동 백필 실패: 8초 타임아웃

- 증상: 신규 크리에이터의 과거 데이터를 채우는 백필이 이틀 연속 실패, 7명의 데이터 누락
- 원인: 수백만 행 결제 테이블에서 크리에이터별 첫 결제 시각을 구하는 조회가 8초 제한 초과. 단일 인덱스만 있어서 넓은 범위를 훑는 구조
- 조치: 타임아웃이 나면 그 건만 건너뛰고 기록. 이어서 복합 인덱스를 `CONCURRENTLY`로 적용
- 결과: 같은 조회 8.07초에서 0.07초

```sql
-- 이름은 예시
CREATE INDEX CONCURRENTLY idx_example
  ON payments (creator_id, paid_at);
```

동등 조건 열을 앞에 두고 정렬 열을 뒤에 두면 조건에 맞는 위치에서 바로 첫 행을 읽습니다. 운영 중인 큰 테이블이라 쓰기를 오래 막지 않도록 `CONCURRENTLY`를 택했습니다. 전체 과정은 [운영 DB 조회 8.07초에서 0.07초로]({{ '/troubleshooting/db-index/' | relative_url }})에 있습니다.

### 6.2 골드 적재 누락: 게이트웨이 502

- 증상: 골드 적재가 0.8초 만에 끝나 하루치 데이터 누락
- 원인: 게이트웨이의 일시 단절로 추정(확정 못 함)
- 조치: 수동 재적재로 복구. 같은 상황에 사람이 개입하지 않도록 공통 재시도 모듈 작성
- 결과: 10, 20, 40, 80초 간격 재시도와 키 기준 upsert로 재실행 시 같은 결과 보장

```
재시도: 네트워크 오류, 5xx, 일부 DB 연결 오류, 빈 응답
즉시 실패: 4xx, 제약 위반, 쿼리 오류
```

## 7. 핵심 기술과 코드

| 기술 | 쓴 곳 |
| --- | --- |
| Pulumi | S3, ECR, IAM 정의 |
| Helm, Kustomize | 환경별 배포 구성 |
| GitHub Actions, Flux | 이미지 게시와 GitOps 배포 |
| PostgreSQL 인덱스 설계 | 백필 타임아웃 해결 |
| Python | 감시 센서와 재시도 모듈 |
| Shell | 로컬 Grafana 실행 스크립트 `run.sh` |

## 8. 회고

### 성과

- 운영 환경에서 브론즈, 실버, 골드 단계가 도는 상태까지 도달
- 실패, 누락, 지연, 정체를 구분하는 감시 체계 구성
- 변경 절차와 승격 규칙 문서화

### 개선점

- 골드 서빙 DB의 RDS 이전
- 백업과 복구 목표(RPO와 RTO) 정의
- 내부 도구 화면의 사용자 단위 인증(OAuth2 Proxy 설계와 PR 작성까지 진행)
- 재시도 모듈이 운영에서 실제 502를 복구한 기록 확인
EOF_MD
mkdir -p _projects
cat > _projects/devcourse-platform.md <<'EOF_MD'
---
layout: page
order: 2
title: 농수산물 가격 비교 대시보드 인프라
description: AWS 인프라 구축과 인스턴스 자동 기동. 최종 프로젝트 8팀 중 2위
image: devcourse-aws.svg
keywords: AWS | EC2 | RDS | Athena | Lambda
---
## 한눈에 보기

- **문제** 팀이 로컬에서 검증한 데이터 파이프라인을 올릴 AWS 환경이 필요했습니다. 비용 때문에 멈추는 EC2와 RDS를 매일 손으로 켜야 했습니다.
- **한 일** EC2, RDS, S3, Athena로 환경을 구축하고 인스턴스를 자동으로 켜는 Lambda를 만들었습니다.
- **결과** 파이프라인이 매일 자동으로 돌고 대시보드가 RDS를 조회합니다. 최종 프로젝트는 8팀 중 2위였습니다.
- **내 역할** AWS 인프라 구축, Streamlit 환경과 공통 레이아웃. ETL과 ELT, dbt, 대시보드 화면, CI/CD는 팀원이 맡았습니다.

## 1. 프로젝트 요약

| 항목 | 내용 |
| --- | --- |
| 기간 | 2025.11 ~ 2026.01 |
| 과정 | 프로그래머스 데이터 엔지니어링 데브코스 7기 최종 프로젝트, 4인 팀 |
| 주제 | KAMIS 농수산물 가격을 수집해 유통 채널, 지역, 계절별로 비교하는 대시보드 |
| 담당 | AWS 인프라 구축, Streamlit 환경과 공통 레이아웃 구성 |
| 팀원 담당 | ETL과 ELT 로직, dbt 모델, 대시보드 화면, CI/CD |
| 기술 | EC2, VPC, S3, Glue Data Catalog, Athena, RDS, Lambda, EventBridge, CloudWatch, Docker |

팀의 ETL과 ELT 로직은 로컬(Docker, MinIO)에서 먼저 검증했습니다. 저는 이 로직을 올릴 AWS 환경을 만들었습니다.

## 2. 아키텍처

<figure><img src="{{ '/assets/img/devcourse-aws.svg' | relative_url }}" alt="데브코스 AWS 구성도"></figure>

매일 UTC 01:00(KST 10:00)에 Airflow의 마스터 DAG가 아래 순서로 실행합니다.

| 단계 | 내용 | 저장 위치 |
| --- | --- | --- |
| Raw | KAMIS API 수집, 원본 JSON 그대로 저장 | S3 |
| Silver | 정제와 표준화, 월 단위 Hive 파티션 Parquet | S3 |
| Gold | dbt가 Athena로 Silver를 읽어 마트 생성, Parquet | S3 |
| RDS 적재 | Airflow DAG가 Gold 마트를 PostgreSQL에 전량 적재 | RDS |

Airflow와 dbt는 같은 EC2에서 각각 Docker 컨테이너로 돕니다. Airflow DAG가 Docker 소켓으로 dbt 컨테이너를 실행하는 구조입니다. 대시보드는 별도 EC2의 Streamlit이 RDS를 조회합니다.

### 구성 선택 이유

| 선택 | 이유 |
| --- | --- |
| EC2 두 대 모두 t3.medium | 데이터 변환(Airflow)과 시각화(Streamlit) 서버의 메모리를 각각 확보하려고 |
| RDS db.t3.micro | 프로젝트 규모와 마트의 조회 빈도를 따져 비용 대비 충분하다고 판단 |
| Gold를 RDS에 한 번 더 적재 | 반복 조회에서 Athena가 느렸기 때문. 같은 쿼리 기준 PostgreSQL 약 0.1초 이내, Athena 약 1.5초 이내 |
| 로컬에서 먼저 검증 | Glue와 Athena 같은 낯선 서비스를 올리기 전에 데이터 흐름을 익히고 설계 오류를 먼저 찾으려고 |

## 3. 인프라 구축

- 컴퓨팅: Airflow용 EC2와 Streamlit용 EC2, 둘 다 t3.medium
- 네트워크: VPC 안에 두 EC2와 RDS 배치
- 접근 제어: EC2는 운영자 IP와 내부 통신 포트(SSH 22, 웹 8080과 8501)만 허용. RDS는 인터넷(0.0.0.0/0)을 막고 EC2 보안 그룹에서 오는 연결만 허용
- 저장과 조회: S3 Parquet, Glue Data Catalog, Athena
- 데이터베이스: RDS PostgreSQL

## 4. CI/CD와 운영 자동화

배포 자동화(GitHub Actions)는 팀원이 만들었고, 배포 대상 서버의 접근 설정은 제가 맡았습니다.

운영 자동화로는 인스턴스 자동 기동을 만들었습니다. 프로젝트 환경은 비용 때문에 21시, 01시, 05시, 09시에 인스턴스를 자동으로 멈췄습니다. 아침마다 EC2와 RDS를 손으로 켜야 했습니다.

- 매일 09:01(KST)에 EventBridge가 Lambda를 실행해 파이프라인 시작 전에 인스턴스 기동
- Lambda(Python, Boto3): EC2와 RDS 상태 확인 후 start API 호출
- IAM: 대상 EC2와 RDS의 `Start` 동작만 허용하는 인라인 정책으로 최소 권한 적용
- 실행 로그와 오류: CloudWatch Logs에 기록

## 5. 모니터링과 백업

- 모니터링: CloudWatch로 인프라 자원 사용량을 살피고 임계치를 넘으면 메일 알림
- 백업: 구성하지 않음. 프로젝트 종료 뒤 자원 반납에 대비해 로컬 환경에서 다시 만들 수 있게 준비

## 6. 트러블슈팅

### 6.1 EC2 전체 멈춤: OOM Killer

- 증상: Airflow 웹 UI에서 접속 정보를 등록하는 순간 인스턴스 전체가 응답 없음
- 원인: 메모리 3.7GiB에 Celery 동시 실행 16이 맞지 않아 커널의 OOM Killer가 프로세스 종료. `dmesg`와 Worker 로그의 SIGKILL로 확인
- 조치: Swap 2GB로 접속 복구, `AIRFLOW__CELERY__WORKER_CONCURRENCY`를 16에서 2로 변경
- 결과: 워크플로우 정상 실행

전체 과정은 [EC2 멈춤, 원인은 OOM Killer]({{ '/troubleshooting/ec2-oom/' | relative_url }})에 있습니다.

### 6.2 대시보드 조회 지연: Athena에서 RDS로

- 증상: 소량 데이터를 반복 조회하는데도 응답이 수 초 걸림
- 원인: 쿼리마다 객체 스캔과 메타데이터 로딩이 반복되는 Athena의 구조
- 조치: 같은 쿼리를 로그로 비교해 PostgreSQL 약 0.1초, Athena 약 1.5초를 확인하고 RDS 도입
- 결과: Gold 마트를 RDS에 적재해 대시보드가 RDS를 조회

## 7. 핵심 기술과 코드

| 기술 | 쓴 곳 |
| --- | --- |
| `free`, `dmesg`, 커널 로그 | 메모리 부족 진단 |
| `fallocate`, `mkswap`, `swapon` | Swap 구성 |
| EventBridge와 Lambda(Boto3) | 인스턴스 자동 기동 |
| IAM 인라인 정책, 보안 그룹 | 최소 권한과 접근 제어 |

## 8. 회고

### 성과

- 서버 한 대의 메모리 한계를 로그로 확인하고 설정으로 해결
- 수동으로 하던 아침 기동을 자동화

### 개선점

- 같은 동시 실행 값은 인스턴스 크기가 바뀌면 달라지므로 측정 기반으로 재설정
- Airflow가 EC2 한 대에 몰려 있어 컨테이너 오케스트레이션(ECS Fargate 등)으로 전환 검토
- 백업과 알림 기준 보강
EOF_MD
mkdir -p _troubleshooting
cat > _troubleshooting/ec2-oom.md <<'EOF_MD'
---
layout: page
order: 1
title: EC2 멈춤, 원인은 OOM Killer
description: free와 dmesg로 OOM Killer를 확인하고 동시 실행 수를 16에서 2로 조정
image: oom.svg
keywords: Linux | AWS EC2
---
<p class="meta">데브코스 최종 프로젝트 | 4인 팀 | AWS 인프라 담당 | 2025.11 ~ 2026.01</p>

응답하지 않던 EC2의 원인은 커널의 OOM Killer였습니다. Swap으로 접속은 복구했지만 워크플로우는 계속 죽었습니다. 남은 원인은 Airflow Celery의 동시 실행 수 16이었고, 이 값을 2로 낮춰 해결했습니다.

## 상황

Airflow를 Docker Compose로 로컬에서 검증한 뒤 EC2 t3.medium(메모리 3.7GiB)에 올렸습니다. 웹 UI에서 접속 정보를 등록하려는 순간 화면이 멈췄습니다. 인스턴스 전체가 응답하지 않았습니다.

## 첫 가설: 웹 서버 문제

처음에는 웹 서버 문제라고 생각했습니다. 강제 재시작 뒤 UI 대신 CLI로 같은 작업을 했는데 똑같이 멈췄습니다. UI는 원인에서 제외하고 메모리부터 확인했습니다.

```
$ free -h
```

전체 3.7GiB 중 2.9GiB(78%)가 사용 중이었고 가용 메모리는 약 577MiB였습니다. 멈춘 것인지 종료된 것인지 가르려고 커널 로그를 검색했습니다.

```
sudo grep -i "out of memory \|oom\|kill" /var/log/syslog   > /tmp/oom_check.log
sudo grep -i "out of memory \|oom\|kill" /var/log/kern.log >> /tmp/oom_check.log
sudo dmesg | grep -i "out of memory \|oom\|kill"           >> /tmp/oom_check.log
grep -i "killed process" /tmp/oom_check.log
```

커널이 메모리 압박 속에서 프로세스를 종료하고 있었습니다. 밖에서 보면 먹통과 같았습니다.

<figure><img src="{{ '/assets/img/oom.svg' | relative_url }}" alt="OOM 분석 흐름"><figcaption>증상에서 조치까지의 순서</figcaption></figure>

## Swap 구성: 접속은 복구, 실행은 실패

```
sudo fallocate -l 2G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
```

접속 정보 등록은 됐습니다. 그런데 DAG를 돌리자 워크플로우 36개가 만들어지고도 하나도 실행되지 않았습니다. Worker 로그에서 원인이 보였습니다.

```
Process 'ForkPoolWorker-1' exited with 'signal 9 (SIGKILL)'
```

## 조치: 동시 실행 수 조정

Celery 기본 동시 실행 수 16은 이 인스턴스 메모리에 비해 크다고 판단했습니다. Swap은 여유를 조금 벌어 준 정도였습니다.

| 항목 | 변경 전 | 변경 후 |
| --- | --- | --- |
| EC2 Swap | 없음 | 2GB |
| `AIRFLOW__CELERY__WORKER_CONCURRENCY` | 16 | 2 |

변경 뒤 워크플로우가 정상 실행됐습니다. t3.large로 올리면 비용이 계속 들어서 설정을 맞추는 쪽을 골랐습니다.

## 개선점

- 2는 이 인스턴스에 맞춘 값입니다. 작업량이 늘면 메모리 사용량을 측정해 다시 정합니다.
- 단일 노드에서는 LocalExecutor로 메시지 브로커(Redis)를 빼면 메모리를 더 아낄 수 있습니다.
- 규모가 커지면 Worker 분리나 MWAA를 검토합니다.
EOF_MD
mkdir -p _troubleshooting
cat > _troubleshooting/db-index.md <<'EOF_MD'
---
layout: page
order: 2
title: 운영 DB 조회 8.07초에서 0.07초로
description: 타임아웃 원인을 인덱스 구조에서 찾아 복합 인덱스로 해결
image: index.svg
keywords: PostgreSQL | 원인 분석
---
<p class="meta">팬딩 AI&amp;DATA팀 | 2026.11</p>

백필 실패의 원인은 인덱스 구조였습니다. 복합 인덱스를 설계해 적용했고, 같은 조회가 8.07초에서 0.07초로 줄었습니다.

## 상황

신규 크리에이터의 과거 데이터를 채우는 자동 백필이 DB의 8초 statement timeout에 걸렸습니다. 이틀 연속 실패했고 신규 크리에이터 7명의 과거 데이터가 비었습니다.

## 원인 분석

실패한 조회는 수백만 행 규모의 결제 테이블에서 크리에이터별 첫 결제 시각을 구하는 쿼리였습니다. 크리에이터 식별자와 결제 시각에 단일 인덱스가 따로 있을 뿐이어서 조건에 맞는 행을 넓게 훑어야 했습니다. 직접 실행하면 8.67초와 6.24초가 걸려 타임아웃과 맞아떨어졌습니다.

## 임시 대응

타임아웃(SQLSTATE 57014)이 나면 그 건만 건너뛰고 기록하게 했습니다. 한 건 때문에 다른 크리에이터 작업이 멈추는 일을 막으려는 조치였습니다.

## 인덱스 설계

```sql
-- 테이블, 열, 인덱스 이름은 예시
CREATE INDEX CONCURRENTLY idx_example
  ON payments (creator_id, paid_at);
```

동등 조건 열을 앞에 두고 정렬 열을 뒤에 두면 조건에 맞는 위치에서 바로 첫 행을 읽습니다. 운영 중인 큰 테이블이라 적재 쓰기를 오래 막지 않도록 `CONCURRENTLY`로 만들었습니다. 롤백 SQL과 적용 후 확인 쿼리도 함께 준비했습니다.

## 결과

<figure><img src="{{ '/assets/img/index.svg' | relative_url }}" alt="변경 전후 조회 시간 비교"><figcaption>같은 조회 1건의 응답 시간. 전체 파이프라인 시간이나 데이터 복구율은 아님</figcaption></figure>
EOF_MD
mkdir -p _troubleshooting
cat > _troubleshooting/alerting.md <<'EOF_MD'
---
layout: page
order: 3
title: 누락과 정체까지 잡아내는 감시 센서
description: 다섯 가지 상태를 구분해 Slack으로 알리고 일시 오류는 재시도로 해소
image: alerting.svg
keywords: Python | Slack
---
<p class="meta">팬딩 AI&amp;DATA팀 | 2026.11 ~ 12 | Python</p>

실행 실패, 검사 실패, 누락, 지연, 정체를 구분해 Slack으로 알리는 감시 센서입니다. 일시적인 오류는 공통 재시도 모듈이 넘깁니다.

## 감시 대상 분류

실패 알림만으로는 아예 실행되지 않은 날과 멈춰 있는 실행을 알 수 없다고 판단했습니다. 그래서 감지할 상태를 다섯 가지로 나눴습니다.

<figure><img src="{{ '/assets/img/alerting.svg' | relative_url }}" alt="감시 대상 다섯 가지"></figure>

| 대상 | 기준 |
| --- | --- |
| 실행 실패 | 실패 상태가 되면 60초 주기로 알림 |
| 검사 실패 | 성공한 실행에서도 데이터 검사가 ERROR이면 알림(WARN은 제외) |
| 누락 | 전일 실행이 없고 기준 시각이 지난 경우 |
| 완료 지연 | 첫 실행 생성 후 70분 안에 성공이 없는 경우 |
| 정체 | 실행 중인데 마지막 이벤트로부터 20분이 지난 경우 |

같은 기준일, 작업, 유형은 한 번만 알립니다. Slack 전송이 실패하면 기록을 남기지 않아서 다음 주기에 다시 시도합니다. 시각 경계(19분과 20분)를 가르는 단위 테스트는 35건입니다. 개발 환경에서 일부러 낸 실패는 약 70초 뒤 감지됐습니다(한 번의 시험 결과이며 운영 전체의 탐지 시간은 아님). 일부 감시는 기본값이 꺼져 있습니다.

## 일시 오류 재시도

게이트웨이 502 한 번에 골드 적재가 0.8초 만에 끝나 하루치 데이터가 비었습니다. 수동 재적재로 복구했습니다. 원인은 게이트웨이의 일시 단절로 추정하며 확정하지는 못했습니다. 같은 상황이 반복돼도 사람이 개입하지 않도록 공통 재시도 모듈을 만들었습니다.

```
재시도: 네트워크 오류, 5xx, 일부 DB 연결 오류, 빈 응답
간격:   10초, 20초, 40초, 80초 (최대 5회 시도)
즉시 실패: 4xx, 제약 위반, 쿼리 오류
```

다시 실행해도 결과가 같도록 기록은 키 기준 upsert로 바꿨습니다. 변경 전에는 실패하고 변경 후에는 통과하는 테스트를 추가했습니다.

## 개선점

- 재시도 모듈이 운영에서 실제 502를 복구한 기록 확인
- 감시 센서 기본값 활성화 범위 조정
EOF_MD
mkdir -p _troubleshooting
cat > _troubleshooting/readonly-grafana.md <<'EOF_MD'
---
layout: page
order: 4
title: 쓰기 권한 없는 운영 화면 공유
description: 조회 전용 DB 역할과 Shell 스크립트로 팀이 같은 화면을 확인
image: roles.svg
keywords: Shell | 권한 분리
---
<p class="meta">팬딩 AI&amp;DATA팀 | 2026.12 | Shell</p>

팀원 누구나 운영 실행 상태를 볼 수 있도록 조회 전용 DB 역할과 로컬 Grafana 실행 스크립트를 만들었습니다.

## 문제

팀의 기준 환경은 운영(prod)인데 팀원은 개발(dev) 접속 정보만 받아 운영 실행 상태를 볼 방법이 없었습니다. 기존 운영 계정은 쓰기 권한이 있어 그대로 나눠 줄 수 없다고 판단했습니다. 공용 클러스터에는 Grafana를 따로 올릴 수도 없었습니다.

## 조회 전용 역할과 로컬 실행

조회만 가능한 DB 역할을 따로 만들고, 각자 로컬에서 같은 방식으로 Grafana를 띄우게 했습니다.

<figure><img src="{{ '/assets/img/roles.svg' | relative_url }}" alt="조회 경로와 쓰기 경로의 분리"><figcaption>파란 선은 조회, 빨간 선은 쓰기. 서비스 DB가 아닌 실행 상태 메타데이터 DB</figcaption></figure>

- 조회 전용 역할 설계와 생성 PR 작성: `SELECT`만 허용, 기본 읽기 전용 트랜잭션, statement timeout 30초
- `run.sh` 작성: 접속 값을 환경별로 골라 컨테이너에 전달, 값을 인자나 로그에 남기지 않음

## 검증

- 운영 대시보드가 열리고 실행 이력이 조회됨(HTTP 200)
- 조회 전용 역할로 `UPDATE`와 `CREATE TABLE`을 시도하면 거부됨
- ShellCheck 통과

## 개선점

- 각자 로컬에서 실행하는 구조라 상시 모니터링과 알림 없음
- 접속 정보를 기존 개발 환경의 비밀 파일에서 가져오는 방식
EOF_MD
mkdir -p _troubleshooting
cat > _troubleshooting/gitops.md <<'EOF_MD'
---
layout: page
order: 5
title: 데이터 실행 환경의 코드화와 Git 배포
description: Pulumi, GitHub Actions, Flux 흐름 안에서 구성 정의와 이미지 게시 담당
image: gitops.svg
keywords: IaC | GitOps
---
<p class="meta">팬딩 AI&amp;DATA팀 | 2026.11 ~ 12</p>

데이터 실행 환경의 구성을 코드로 정의하고 변경을 PR로 올려 배포까지 이어지게 했습니다.

## 상황

데이터 작업은 공용 작업 실행 환경의 자원과 스케줄을 쓰고 있었습니다. 설정을 바꿀 때마다 DevOps에 요청해야 했고, 메모리 초과로 정기 실행이 실패하기도 했습니다. 그래서 기존 EKS 클러스터 안에 데이터 전용 영역을 구성했습니다.

## 담당 범위

기존 EKS 클러스터와 배포 표준 위에서 데이터 워크로드의 구성 정의와 코드, 변경 PR을 맡았습니다.

<figure><img src="{{ '/assets/img/gitops.svg' | relative_url }}" alt="이미지 게시와 배포 흐름"><figcaption>Actions는 클러스터에 직접 배포하지 않음. dev와 prod는 저장소와 태그가 분리됨</figcaption></figure>

## 한 일

- Pulumi로 AWS 자원(S3, ECR, IAM)을, Helm과 Kustomize로 환경별 배포 구성을 코드로 정의
- GitHub Actions로 dev와 main 브랜치별 ECR 이미지 게시 워크플로우 작성, 베이스 이미지는 digest로 고정
- 게시 전에 Dagster 정의를 실제로 로딩하는 검증 단계 추가
- 인프라와 배포 변경 절차, dev에서 main으로의 승격 규칙, 인프라 요청 방법을 문서로 정리
- 컨테이너를 non-root로 전환하고 CI의 권한 오류(root 소유 폴더에 쓰기 불가) 수정

처음에는 모듈 import만 확인했습니다. 지연 로딩 때문에 깨진 정의를 놓칠 수 있다는 리뷰를 받고 정의 검증 명령으로 바꿨습니다.

## 개선점

- 내부 도구 화면에 사용자 단위 인증이 없음. OAuth2 Proxy 설계와 dev 배포 구성 PR 작성까지 진행
- 골드 서빙 DB의 RDS 이전
EOF_MD
echo "---- 확인 ----"
grep -n '^title:' _projects/*.md
echo "[git ls-files projects] (비어 있어야 함)"; git ls-files projects
ls assets/img || true
git status --short || true
