---
type: Learning
title: Studio screenshot black-viewport gotcha
description: "Game state can be fully healthy (camera 5 studs from character, ClockTime 14, health 100, all parts present) yet screenshots show a black 3D world: Studio's vie"
tags: [studio, screenshots, qa]
timestamp: "2026-12-01T21:47:28.935Z"
---

# Studio screenshot black-viewport gotcha

Game state can be fully healthy (camera 5 studs from character, ClockTime 14, health 100, all parts present) yet screenshots show a black 3D world: Studio's viewport is not visible to capture when the Studio window is minimized/occluded on the desktop. HUD parts render fine; the black frame is a capture artifact, not a bug. Bring Studio to foreground before shooting.
