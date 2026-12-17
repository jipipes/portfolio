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
