---
type: Learning
title: Building placement registers state before visuals
description: Placement flow historically registered state only; the building kit visual/interaction layer (LTY-23) was queued for M3, leaving placed buildings invisible on t
tags: [buildings, boot-order, m3]
timestamp: "2026-12-01T21:59:43.860Z"
---

# Building placement registers state before visuals

Placement flow historically registered state only; the building kit visual/interaction layer (LTY-23) was queued for M3, leaving placed buildings invisible on the map. The visual + walk-up 'Manage' interaction was pulled forward from M3 and wired via a BuildingsSystem added to boot order.
