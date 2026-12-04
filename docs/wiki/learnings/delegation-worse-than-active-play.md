---
type: Learning
title: Delegation must stay strictly worse than active play
description: "Question 10 analysis surfaced a design constraint: because the game has a real-time clock, players are often away, so delegation must remain viable — but a sing"
tags: [game-design, delegation]
resource: docs/adr/010-operational-middle-delegation.md
timestamp: "2026-12-01T18:26:29.980Z"
---

# Delegation must stay strictly worse than active play

Question 10 analysis surfaced a design constraint: because the game has a real-time clock, players are often away, so delegation must remain viable — but a single manager making delegation ≈ active play would hollow the loop. This pushes toward archetype-agnostic levers (price, stock, staff/shift, quality) with a manager efficiency penalty (~±10%) rather than per-archetype unique processes (content cost multiplies with catalog size).
