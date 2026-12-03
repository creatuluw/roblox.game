---
type: Learning
title: Two rojo.exe serve PIDs can be one logical server (rokit shim + child)
description: "Two racing rojo.exe processes on port 34872 turned out to be the rokit shim and its child — one logical server. Also: git-bash eats `/PID` flags (use double-sla"
tags: [rojo, windows, debugging]
timestamp: "2026-12-02T15:07:15.959Z"
---

# Two rojo.exe serve PIDs can be one logical server (rokit shim + child)

Two racing rojo.exe processes on port 34872 turned out to be the rokit shim and its child — one logical server. Also: git-bash eats `/PID` flags (use double-slash escape), and rojo's status API is websocket-only (no HTTP status).
