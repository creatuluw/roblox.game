---
type: Learning
title: selene exclusion machinery is unreliable for defs files
description: "Selene's top-level `exclude` array and glob patterns failed to match the `declare`-syntax definitions file, and `[files]` table syntax didn't parse either. Robu"
tags: [selene, luau, linting]
timestamp: "2026-12-01T17:43:40.488Z"
---

# selene exclusion machinery is unreliable for defs files

Selene's top-level `exclude` array and glob patterns failed to match the `declare`-syntax definitions file, and `[files]` table syntax didn't parse either. Robust fix: don't rely on exclusion — pass explicit paths to selene from the gate script. Also selene's TOML parser rejects tabs inside arrays.
