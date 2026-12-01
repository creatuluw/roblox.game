---
type: System Overview
title: Overview
description: What this project contains and its structure.
timestamp: "2026-12-01T17:16:35.393Z"
---

# Overview

**roblox.game** is a fresh project workspace intended for Roblox game development. As of this bootstrap it contains no source code yet — no README, no package manifest, and no game scripts. The repository currently holds only agent tooling state and this documentation bundle, making `docs/wiki/` the single substantive content area.

The wiki lives at `docs/wiki/` as an OKF (Open Knowledge Format) bundle. It holds the project overview (this file), a glossary of Roblox-development vocabulary, an architecture concept folder (currently just the file tree), and a `pages/` subfolder with templates for recording concepts, entities, and artifacts as the project grows. The wiki is the authoritative map of the codebase: future sessions should locate things via this bundle before grepping.

Agent working state lives in `.pi/todos/` (empty at bootstrap), which stores Pi session todo lists and is ephemeral — it is excluded from wiki staleness tracking. The `.wiki_ignore` file at the root controls what the wiki considers "changed" and already ignores the wiki itself plus common build/dependency directories (`node_modules/`, `dist/`, `build/`, etc.) for when real code arrives.

When game code is added (Luau scripts, Rojo project files, asset folders), this overview and the architecture file tree should be updated to describe the new structure — that is the primary maintenance duty of each sync.
