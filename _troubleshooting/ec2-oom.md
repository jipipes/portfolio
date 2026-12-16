---
layout: page
order: 1
title: 서버가 멈춘 줄 알았는데 OOM이었습니다
description: free와 dmesg로 OOM Killer를 확인하고, 동시 실행 수 16을 2로 낮춘 과정
image: oom.svg
keywords: Linux, AWS EC2
---
<p class="meta">데브코스 최종 프로젝트, 4인 팀, AWS 인프라 담당, 2025.11 ~ 2026.01</p>

응답하지 않던 EC2의 원인은 커널의 OOM Killer였습니다. Swap으로 접속은 되살렸지만 워크플로우는 계속 죽었고, 남은 원인은 Airflow Celery의 동시 실행 수 16이었습니다. 이 값을 2로 낮춰 해결했습니다.

## 상황

Airflow를 Docker Compose로 로컬에서 검증한 뒤 EC2 t3.medium(메모리 3.7GiB)에 올렸습니다. 웹 UI에서 접속 정보를 등록하려는 순간 화면이 멈췄고, 인스턴스 전체가 응답하지 않았습니다.

## 웹 서버 문제로 보았다가 접었습니다

처음에는 웹 서버 문제라고 생각했습니다. 강제 재시작 뒤 UI 대신 CLI로 같은 작업을 했는데 똑같이 멈췄습니다. UI는 원인이 아니라고 판단하고 메모리부터 확인했습니다.

```
$ free -h
```

전체 3.7GiB 중 2.9GiB(78%)가 이미 사용 중이었고 가용 메모리는 약 577MiB였습니다. 멈춘 것인지 종료된 것인지 가르려고 커널 로그를 검색했습니다.

```
sudo grep -i "out of memory \|oom\|kill" /var/log/syslog   > /tmp/oom_check.log
sudo grep -i "out of memory \|oom\|kill" /var/log/kern.log >> /tmp/oom_check.log
sudo dmesg | grep -i "out of memory \|oom\|kill"           >> /tmp/oom_check.log
grep -i "killed process" /tmp/oom_check.log
```

커널이 메모리 압박 속에서 프로세스를 종료하고 있었습니다. 밖에서 보면 먹통과 같았습니다.

<figure><img src="{{ '/assets/img/oom.svg' | relative_url }}" alt="OOM 분석 흐름"><figcaption>증상에서 조치까지의 순서</figcaption></figure>

## Swap으로 접속은 복구, 실행은 실패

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

## 동시 실행 수를 인스턴스 크기에 맞췄습니다

Celery 기본 동시 실행 수 16은 이 인스턴스 메모리에 비해 크다고 판단했습니다. Swap은 여유를 조금 벌어 준 정도였습니다.

| 항목 | 변경 전 | 변경 후 |
| --- | --- | --- |
| EC2 Swap | 없음 | 2GB |
| `AIRFLOW__CELERY__WORKER_CONCURRENCY` | 16 | 2 |

변경 뒤 워크플로우가 정상 실행됐습니다. t3.large로 올리면 비용이 계속 들기 때문에, 원인이 설정에 있다고 판단해 설정을 맞추는 쪽을 골랐습니다.

## 남은 일

2는 이 인스턴스에 맞춘 값입니다. 작업량이 늘면 메모리 사용량을 재서 다시 정해야 합니다. 단일 노드라면 LocalExecutor로 메시지 브로커(Redis)를 빼서 메모리를 더 아낄 수 있고, 규모가 커지면 Worker 분리나 MWAA를 검토할 수 있습니다.
