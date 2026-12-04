---
type: Learning
title: "execute_luau has PluginSecurity: direct Script.Source writes bypass the Rojo widget"
description: The Assistant's execute_luau can write `Script.Source` directly with PluginSecurity, enabling a fully programmatic sync path that bypasses the Rojo widget entir
tags: [rojo, plugin-security, screenshots]
resource: tools/studio-mcp.cmd
timestamp: "2026-12-02T15:07:15.972Z"
---

# execute_luau has PluginSecurity: direct Script.Source writes bypass the Rojo widget

The Assistant's execute_luau can write `Script.Source` directly with PluginSecurity, enabling a fully programmatic sync path that bypasses the Rojo widget entirely. Plugin-context HttpService is gated by an Assistant MCP-layer localhost allowlist (not Roblox's), so a HTTP-carrier bulk sync needs that allowlist flag. Also: `PrintWindow` captures Studio's surface even when occluded — use it instead of screen-region captures when the user is actively using the machine.

This is the primitive behind the proven full-sync procedure ([[byte-exact-studio-sync-without-rojo-hash-diff]]): hash-diff the place against disk, then codemode bash → execute_luau Source writes for exactly the differing scripts — 56/56 byte-identical on 2026-12-03.
