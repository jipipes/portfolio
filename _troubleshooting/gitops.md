---
layout: page
order: 5
title: 데이터 실행 환경을 코드와 Git으로 옮겼습니다
description: Pulumi, GitHub Actions, Flux 흐름 안에서 구성 정의와 이미지 게시를 맡았습니다
image: gitops.svg
keywords: IaC, GitOps
---
<p class="meta">팬딩 AI&amp;DATA팀, 2026.11 ~ 12</p>

데이터 실행 환경의 구성을 코드로 정의하고, 변경을 PR로 올려 배포까지 이어지는 흐름을 만들었습니다.

## 상황

데이터 작업은 공용 작업 실행 환경의 자원과 스케줄을 쓰고 있었습니다. 설정을 바꿀 때마다 DevOps에 요청해야 했고, 메모리 초과로 정기 실행이 실패하는 일도 있었습니다. 이를 기존 EKS 클러스터 안의 데이터 전용 영역으로 옮겼습니다.

## 내가 맡은 범위

요구사항 정리, 설계, 코드와 변경 PR 작성을 맡았습니다. 리뷰, 머지, 적용은 DevOps가 했습니다. EKS와 배포 표준은 DevOps가 만든 것을 따랐고, 클러스터 전체를 제가 구축한 것은 아닙니다.

<figure><img src="{{ '/assets/img/gitops.svg' | relative_url }}" alt="이미지 게시와 배포 흐름"><figcaption>Actions는 클러스터에 직접 배포하지 않습니다. dev와 prod는 저장소와 태그가 분리돼 있습니다.</figcaption></figure>

## 한 일

- Pulumi로 AWS 자원(S3, ECR, IAM)을, Helm과 Kustomize로 환경별 배포 구성을 코드로 정의
- GitHub Actions로 dev, main 브랜치별 ECR 이미지 게시 워크플로우 작성, 베이스 이미지는 digest로 고정
- 게시 전에 Dagster 정의를 실제로 로딩해 보는 단계 추가. 처음에는 모듈 import만 확인했는데, 지연 로딩 때문에 깨진 정의를 놓칠 수 있다는 리뷰를 받아 정의 검증 명령으로 바꿈
- 인프라와 배포 변경 절차, dev에서 main으로의 승격 규칙, 인프라 요청 방법을 문서로 정리
- 컨테이너를 non-root로 돌리도록 변경. 전환 중 CI에서 난 권한 오류(root 소유 폴더에 쓰기 불가)도 수정. 운영 첫 실행 전에 한 보안 정리였음

## 현재 상태

브론즈, 실버, 골드 단계가 운영 환경에서 실행 중입니다. 골드 서빙 DB의 RDS 이전은 진행 중입니다. 내부 도구 화면에 사용자 단위 인증을 붙이는 OAuth2 Proxy는 설계와 dev 배포 구성 PR까지 올렸고 리뷰 중입니다. Ansible과 Terraform은 써 보지 않았습니다. Pulumi와 Flux로 선언한 상태를 코드와 Git으로 맞추는 방식은 경험했습니다.
