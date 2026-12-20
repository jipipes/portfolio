---
layout: page
permalink: /troubleshooting/
title: 트러블슈팅
description: 원인을 찾아 해결한 다섯 가지 사례
---
{% assign items = site.troubleshooting | where_exp: "i", "i.hidden != true" | sort: "order" %}
{% include cards.html items=items %}
