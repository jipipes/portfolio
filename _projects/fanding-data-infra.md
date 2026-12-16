---
layout: page
order: 1
title: 데이터 파이프라인 실행 환경 전환
description: 공유 작업 환경에서 독립된 데이터 전용 인프라로 옮긴 인턴 프로젝트
image: data-infra.svg
keywords: Dagster, EKS, Pulumi, Flux, S3
---
## 1. 프로젝트 요약

| 항목 | 내용 |
| --- | --- |
| 기간 | 2026.07 ~ 2026.12 (인턴 계약 기간) |
| 소속 | 팬딩 AI&DATA팀 |
| 담당 | 요구사항 정리, 설계, 코드와 변경 PR 작성. 리뷰, 머지, 적용은 DevOps 담당 |
| 구성 | Dagster, Kubernetes Job, S3(Parquet), DuckDB, PostgreSQL |
| 도구 | Pulumi, Helm, Kustomize, GitHub Actions, Flux, Grafana |
| 상태 | 브론즈, 실버, 골드 단계 운영 중. 골드 서빙 DB의 RDS 이전 진행 중 |

기존 데이터 작업은 공용 작업 실행 환경의 자원과 스케줄을 함께 썼습니다. 정기 실행이 메모리 초과로 실패했고, 설정을 바꿀 때마다 DevOps 요청이 필요했고, 의존 관계와 백필과 알림 코드를 작업마다 따로 유지했습니다. 이 프로젝트의 목표는 세 가지였습니다.

- 독립된 데이터 워크로드 운영
- 재현 가능한 코드 기반 구성
- 실행 상태의 가시성과 안정성

## 2. 아키텍처

<figure><img src="{{ '/assets/img/data-infra.svg' | relative_url }}" alt="데이터 인프라 구조도"><figcaption>회사 내부 이름은 일반 이름으로 바꿔 다시 그렸습니다. 실선은 데이터 흐름, 점선은 실행 제어와 알림입니다.</figcaption></figure>

흐름은 다섯 단계입니다.

1. 서비스 운영 DB를 직접 읽지 않고, 분석용 DB의 일일 스냅샷을 읽기 전용으로 조회합니다.
2. 브론즈 적재 Job이 원천 데이터를 하루 단위로 S3 `raw/`에 Parquet으로 저장합니다.
3. 실버 변환 Job이 DuckDB로 정제하고 필수 검사를 거쳐 `processed/`에 저장합니다.
4. 검증을 통과한 데이터를 골드 제공 DB(PostgreSQL)에 적재합니다.
5. 대시보드가 골드 제공 DB를 조회합니다.

### 실행 흐름

Job은 Dagster가 EKS의 데이터 전용 노드에서 실행합니다. 사용자 요청이나 스케줄, 센서가 실행을 만들면 대기열을 거쳐 daemon이 동시 실행 조건을 확인하고, Run마다 Job과 Pod가 하나씩 생깁니다.

<figure><img src="{{ '/assets/img/dagster-run-flow.svg' | relative_url }}" alt="Dagster 실행 흐름"></figure>

### 구성을 이렇게 고른 이유

| 선택 | 이유 |
| --- | --- |
| 기존 EKS의 데이터 전용 노드 | DevOps 표준과 맞추기 위해. 상주 ECS의 비용과 Dagster와 AWS Batch 연동 제약도 고려 |
| 비교한 후보 | Airflow, APScheduler, AWS Batch와 EventBridge, Prefect, Argo Workflows, Kubernetes CronJob, ECS, Lambda |
| 탈락 사유(일부) | Lambda는 15분 실행 제한, Airflow는 운영 부담이 상대적으로 큼 |

실행 방식은 로컬 Airflow에서 시작해 상주 서버의 APScheduler, AWS Batch와 Fargate Spot, EKS 순서로 바뀌었습니다.

## 3. 인프라 구축

- AWS 자원(S3, ECR, IAM): Pulumi 코드로 정의
- 환경별 배포 구성: Helm 값과 Kustomize overlay로 dev, main 분리
- Pod 권한: IAM Pod Identity, 비밀 값: Secrets Manager
- 컨테이너: non-root 실행으로 전환. 전환 중 CI에서 난 권한 오류(root 소유 폴더에 쓰기 불가)도 수정
- 작업 방식: 제가 코드와 PR을 작성하고, DevOps가 리뷰, 머지, 적용

EKS와 배포 표준은 DevOps가 만든 것을 따랐고, 클러스터 전체는 제가 구축하지 않았습니다. 제 범위는 데이터 워크로드의 구성 정의입니다.

## 4. CI/CD와 운영 자동화

<figure><img src="{{ '/assets/img/gitops.svg' | relative_url }}" alt="이미지 게시와 배포 흐름"></figure>

PR이 dev나 main에 머지되면 GitHub Actions가 이미지를 빌드해 ECR에 올리고, Flux가 새 태그를 감지해 manifest 저장소에 커밋한 뒤 EKS의 워크로드를 새 이미지로 바꿉니다. Actions는 클러스터에 직접 배포하지 않습니다.

- 베이스 이미지는 digest로 고정
- 게시 전에 Dagster 정의를 실제로 로딩해 보는 검증 추가. 처음에는 모듈 import만 확인했는데, 지연 로딩 때문에 깨진 정의를 놓칠 수 있다는 리뷰를 받아 정의 검증 명령으로 바꿈
- 인프라와 배포 변경 절차, dev에서 main으로의 승격 규칙, 인프라 요청 방법을 문서로 정리

자세한 과정은 [데이터 실행 환경을 코드와 Git으로 옮겼습니다]({{ '/troubleshooting/gitops/' | relative_url }})에 있습니다.

## 5. 모니터링과 백업

모니터링은 세 겹입니다.

| 계층 | 내용 |
| --- | --- |
| 감시 센서 | 실행 실패, 검사 실패, 누락, 완료 지연, 정체를 구분해 Slack 알림 |
| 재시도 | 일시 오류(네트워크, 5xx)는 10, 20, 40, 80초 간격으로 최대 5회 시도 |
| 조회 | 조회 전용 DB 역할과 로컬 Grafana로 팀원이 같은 운영 화면 확인 |

- [누락과 정체까지 잡아내는 감시 센서]({{ '/troubleshooting/alerting/' | relative_url }})
- [쓰기 권한 없이 모두가 운영 화면을 봅니다]({{ '/troubleshooting/readonly-grafana/' | relative_url }})

백업과 복구 목표(RPO와 RTO) 정의는 아직 끝나지 않았습니다. 골드 서빙 DB의 RDS 이전과 함께 정할 예정입니다.

## 6. 트러블슈팅

| 증상 | 원인 | 해결 |
| --- | --- | --- |
| 자동 백필이 이틀 연속 실패 | 결제 테이블 조회가 8초 제한 초과 | 복합 인덱스 추가, 8.07초에서 0.07초. [자세히]({{ '/troubleshooting/db-index/' | relative_url }}) |
| 골드 적재가 0.8초 만에 종료, 하루치 누락 | 게이트웨이 502로 추정(확정 못 함) | 수동 재적재, 공통 재시도 모듈 추가. [자세히]({{ '/troubleshooting/alerting/' | relative_url }}) |

## 7. 핵심 기술과 코드

직접 쓴 코드는 사례 페이지에 발췌했습니다.

| 코드 | 위치 |
| --- | --- |
| 복합 인덱스 DDL, 롤백과 확인 쿼리 | [DB 조회 사례]({{ '/troubleshooting/db-index/' | relative_url }}) |
| 감시 센서 기준과 재시도 정책 | [감시 센서 사례]({{ '/troubleshooting/alerting/' | relative_url }}) |
| 조회 전용 역할과 `run.sh` | [운영 화면 사례]({{ '/troubleshooting/readonly-grafana/' | relative_url }}) |

## 8. 회고

- 운영 환경의 브론즈, 실버, 골드 단계가 도는 것까지 확인했습니다.
- 502의 원인은 확정하지 못했습니다. 추정이라고 적고 재시도로 대응했습니다. 재시도가 실제 502를 복구한 기록은 아직 없습니다.
- 내부 도구 화면에 사용자 단위 인증을 붙이는 OAuth2 Proxy는 설계와 PR까지 올렸고 리뷰 중입니다.
- RDS 이전과 백업 목표 정의가 남아 있습니다.
- Ansible과 Terraform은 써 보지 못했습니다. Pulumi와 Flux로 선언한 상태를 Git으로 맞추는 방식은 경험했습니다.
