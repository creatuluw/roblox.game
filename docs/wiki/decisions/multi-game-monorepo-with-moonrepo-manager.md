---
type: Decision
title: Multi-game monorepo with moonrepo manager
description: "Pivoted from single-game repo to a true multi-game monorepo: moon (moonrepo) as polyglot task manager with affected-graph CI and caching, games as sibling proje"
tags: [architecture, moonrepo, monorepo]
timestamp: "2026-12-01T17:43:40.505Z"
---

# Multi-game monorepo with moonrepo manager

Pivoted from single-game repo to a true multi-game monorepo: moon (moonrepo) as polyglot task manager with affected-graph CI and caching, games as sibling projects under `games/`, shared Luau code in `lib/` referenced by Rojo `$path`, and per-game manifests supporting one Roblox account / Open Cloud.
