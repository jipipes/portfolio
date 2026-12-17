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
