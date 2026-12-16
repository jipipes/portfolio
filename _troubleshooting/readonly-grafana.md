---
layout: page
order: 4
title: 쓰기 권한 없이 모두가 운영 화면을 봅니다
description: 조회 전용 DB 역할과 Shell 스크립트로 팀이 같은 화면을 보게 했습니다
image: roles.svg
keywords: Shell, 권한 분리
---
<p class="meta">팬딩 AI&amp;DATA팀, 2026.12, Shell</p>

팀원 누구나 운영 실행 상태를 볼 수 있도록, 조회 전용 DB 역할과 로컬 Grafana 실행 스크립트를 만들었습니다.

## 문제

팀의 기준 환경은 운영(prod)인데 팀원은 개발(dev) 접속 정보만 받았습니다. 운영 실행 상태를 볼 방법이 없었습니다. 기존 운영 계정은 쓰기 권한이 있어서 그대로 나눠 주면 안 된다고 판단했습니다. 공용 클러스터에는 Grafana를 따로 올릴 수 없었습니다.

## 조회 전용 역할과 로컬 실행

조회만 가능한 DB 역할을 따로 만들고, 각자 로컬에서 같은 방식으로 Grafana를 띄우게 했습니다. 중앙 모니터링을 새로 구축한 것은 아니고, 주어진 제약 안에서 팀이 같은 화면을 보게 한 것입니다.

<figure><img src="{{ '/assets/img/roles.svg' | relative_url }}" alt="조회 경로와 쓰기 경로의 분리"><figcaption>파란 선은 조회, 빨간 선은 쓰기입니다. 서비스 DB가 아닌, 실행 상태를 담은 메타데이터 DB입니다.</figcaption></figure>

- 조회 전용 역할 설계와 생성 PR 작성: `SELECT`만 허용, 기본 읽기 전용 트랜잭션, statement timeout 30초
- `run.sh` 작성: 접속 값을 환경별로 골라 컨테이너에 전달하고, 값을 인자나 로그에 남기지 않음
- 역할 적용과 승인: DevOps 담당

## 검증

- 운영 대시보드가 열리고 실행 이력이 조회됨(HTTP 200)
- 조회 전용 역할로 `UPDATE`와 `CREATE TABLE`을 시도하면 거부됨
- ShellCheck 통과

각자 로컬에서 실행하는 구조라서 상시 켜 두는 중앙 모니터링이나 알림은 없습니다. 접속 정보는 기존 개발 환경의 비밀 파일에서 가져옵니다.
