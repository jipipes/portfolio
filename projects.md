---
layout: page
permalink: /projects/
title: 프로젝트
description: 두 프로젝트를 요약부터 회고까지 같은 순서로 정리
---
{% assign items = site.projects | sort: "order" %}
{% include cards.html items=items cls="big" %}
