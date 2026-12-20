---
layout: page
order: 4
title: 운영 DB 조회 타임아웃 개선
description: 타임아웃 원인을 인덱스 구조에서 찾아 복합 인덱스로 해결. 같은 조회 8.07초에서 0.07초
image: index.svg
keywords: PostgreSQL | 원인 분석
---
<p class="meta">팬딩 AI&amp;DATA팀 | 2026.11</p>

백필 실패의 원인은 인덱스 구조였습니다. 복합 인덱스를 설계해 적용했습니다. 같은 조회가 8.07초에서 0.07초로 줄었습니다.

신규 크리에이터의 과거 데이터를 채우는 자동 백필이 DB의 8초 statement timeout에 걸렸습니다. 이틀 연속 실패했고 신규 크리에이터 7명의 과거 데이터가 비었습니다.

실패한 조회는 수백만 행 규모의 결제 테이블에서 크리에이터별 첫 결제 시각을 구하는 쿼리였습니다. 크리에이터 식별자와 결제 시각에 단일 인덱스가 따로 있을 뿐이어서 조건에 맞는 행을 넓게 훑어야 했습니다. 직접 실행하면 8.67초와 6.24초가 걸려 타임아웃과 맞아떨어졌습니다.

타임아웃(SQLSTATE 57014)이 나면 그 건만 건너뛰고 기록하게 했습니다. 한 건 때문에 다른 크리에이터 작업이 멈추는 일을 막으려는 조치였습니다.

```sql
-- 테이블, 열, 인덱스 이름은 예시
CREATE INDEX CONCURRENTLY idx_example
  ON payments (creator_id, paid_at);
```

동등 조건 열을 앞에 두고 정렬 열을 뒤에 두면 조건에 맞는 위치에서 바로 첫 행을 읽습니다. 운영 중인 큰 테이블이라 적재 쓰기를 오래 막지 않도록 `CONCURRENTLY`로 만들었습니다. 롤백 SQL과 적용 후 확인 쿼리도 함께 준비했습니다.

<figure><img src="{{ '/assets/img/index.svg' | relative_url }}" alt="변경 전후 조회 시간 비교"></figure>
