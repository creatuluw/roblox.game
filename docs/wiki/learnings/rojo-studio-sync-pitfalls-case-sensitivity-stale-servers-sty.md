---
type: Learning
title: "Rojo/Studio sync pitfalls: case sensitivity, stale servers, Stylua"
description: "Three sync gotchas hit during bootstrap fixes: (1) folder names on disk (`systems`) may differ in case from what code expects (`Systems`) — match disk; (2) a pl"
tags: [rojo, stylua, sync, studio]
timestamp: "2026-12-01T21:47:28.946Z"
---

# Rojo/Studio sync pitfalls: case sensitivity, stale servers, Stylua

Three sync gotchas hit during bootstrap fixes: (1) folder names on disk (`systems`) may differ in case from what code expects (`Systems`) — match disk; (2) a play session blocks Edit access and Studio can hold a stale rojo connection pushing no changes — kill only your recorded PIDs and restart the sync server; (3) Stylua reformats (e.g. splitting an `ORDER` assignment across lines) so sed edits silently miss — read the actual file text before string-matching edits.
