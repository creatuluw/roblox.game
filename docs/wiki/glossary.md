---
type: Glossary
title: Glossary
description: Key terms for this project.
timestamp: "2026-12-01T17:16:35.393Z"
---

# Glossary

| Term | Definition |
|------|------------|
| Roblox | The game platform this project targets; games are built from place files containing a 3D scene hierarchy and attached scripts. |
| Luau | Roblox's dialect of Lua — the scripting language used for all game code in this project. |
| Rojo | The standard tool for syncing an external filesystem project (`.rbxl`/`.rbxmx`/Luau files) into Roblox Studio; common convention for file-based Roblox repos like this one. |
| Instance | A node in Roblox's scene tree (e.g. a Part, Script, Model, ScreenGui). Everything in a place is an Instance. |
| Place | A Roblox world file (`.rbxl`) — one playable map/level. A Roblox game ("experience") is made of one or more places. |
| DataModel | The root object of a running Roblox place; organizes services like Workspace, Players, ReplicatedStorage. |
| Service | A singleton DataModel child (Workspace, Players, ReplicatedStorage, ServerScriptService, ...) providing platform functionality. |
| ReplicatedStorage | Service holding assets/scripts shared between server and clients — the usual home for shared modules. |
| ServerScriptService | Service where server-only scripts and modules live. |
| OKF | Open Knowledge Format — the structured markdown convention this wiki bundle (`docs/wiki/`) follows. |
| wiki | The `docs/wiki/` OKF bundle: overview, glossary, architecture concepts, and recorded pages. The authoritative project map. |
| `.wiki_ignore` | Root config listing paths excluded from wiki staleness detection (wiki itself, build/dependency dirs). |
| `.pi/` | Pi agent state directory; `todos/` holds session todo lists (ephemeral, not documentation). |

<!-- Roblox/Luau terms are the expected project vocabulary based on the project's name and purpose; extend as real systems are named. -->
