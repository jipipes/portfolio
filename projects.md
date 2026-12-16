---
layout: page
permalink: /projects/
title: 프로젝트
description: 두 프로젝트를 요약, 설계, 구축, 운영, 트러블슈팅, 회고 순서로 정리했습니다.
---
{% assign items = site.projects | sort: "order" %}
{% include cards.html items=items cls="big" %}
