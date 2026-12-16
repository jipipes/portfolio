---
layout: page
permalink: /troubleshooting/
title: 트러블슈팅
description: 프로젝트 안에서 원인을 찾아 해결한 다섯 가지 기록입니다.
---
회사 내부 자료는 공개해도 되는 범위로 줄였고, 구조도는 직접 다시 그렸습니다.

{% assign items = site.troubleshooting | sort: "order" %}
{% include cards.html items=items %}
