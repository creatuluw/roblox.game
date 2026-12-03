---
type: Learning
title: moon v2 schema changes from v1
description: "moonrepo 2.x dropped the `type` field from `moon.yml` project configs, and task `runFrom` paths became the boolean `runFromWorkspaceRoot: true`. Older moon docs"
tags: [moonrepo, monorepo]
resource: games/starter/moon.yml
timestamp: "2026-12-01T17:43:40.481Z"
---

# moon v2 schema changes from v1

moonrepo 2.x dropped the `type` field from `moon.yml` project configs, and task `runFrom` paths became the boolean `runFromWorkspaceRoot: true`. Older moon docs/config examples referencing these will fail validation.
