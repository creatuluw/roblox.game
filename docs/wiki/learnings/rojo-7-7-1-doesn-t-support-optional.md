---
type: Learning
title: Rojo 7.7.1 doesn't support $optional
description: The Rojo project schema in 7.7.1 rejects both `$optional` and `optional` fields — plain `$path` entries work. Also fresh clones need `wally install` before buil
tags: [rojo, wally]
resource: rokit.toml
timestamp: "2026-12-01T17:43:40.499Z"
---

# Rojo 7.7.1 doesn't support $optional

The Rojo project schema in 7.7.1 rejects both `$optional` and `optional` fields — plain `$path` entries work. Also fresh clones need `wally install` before builds; gate should auto-run it when Packages/ is missing.
