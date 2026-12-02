---
type: Rule
title: Visual fidelity gates must compare against stored refs
description: When adding graphics/map/life-level features to the city, game and e2e visual tests must check output against the stored reference images in `docs/reference/vis
tags: [testing, visual, e2e]
timestamp: "2026-12-01T22:29:42.562Z"
---

# Visual fidelity gates must compare against stored refs

When adding graphics/map/life-level features to the city, game and e2e visual tests must check output against the stored reference images in `docs/reference/visual-refs/` rather than against descriptions. Evidence: user explicitly required high-fidelity testing against the Monopoly Tycoon reference set and added zoomed-out/2D refs mid-turn.
