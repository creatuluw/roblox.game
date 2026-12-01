---
type: Rule
title: Separate API keys for test vs publish
description: When wiring Roblox Open Cloud for CI/testing, use one key with luau-execution-sessions + assets scopes, and create a **separate** publish-only key (`universe-pl
tags: [roblox, security, ci]
timestamp: "2026-12-01T17:59:17.868Z"
---

# Separate API keys for test vs publish

When wiring Roblox Open Cloud for CI/testing, use one key with luau-execution-sessions + assets scopes, and create a **separate** publish-only key (`universe-places:write`) for live shipping. Never reuse the CI/test key for production publishes.
