---
layout: page
hidden: true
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
- GitHub Actions로 dev와 main 브랜치별 ECR 이미지 게시 워크플로우 작성. AWS 인증은 OIDC, 베이스 이미지는 digest로 고정
- 게시 전에 Dagster 정의를 실제로 로딩하는 검증 단계 추가
- 인프라와 배포 변경 절차, dev에서 main으로의 승격 규칙, 인프라 요청 방법을 문서로 정리
- 컨테이너를 non-root로 전환하고 CI의 권한 오류(root 소유 폴더에 쓰기 불가) 수정

처음에는 모듈 import만 확인했습니다. 지연 로딩 때문에 깨진 정의를 놓칠 수 있다는 리뷰를 받고 정의 검증 명령으로 바꿨습니다.

## 개선점

- 내부 도구의 접근 제어 강화. OAuth2 Proxy 도입 설계와 dev 배포 구성 PR 작성까지 진행
- 골드 서빙 DB의 RDS 이전
