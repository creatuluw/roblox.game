---
type: Learning
title: "execute_luau has PluginSecurity: direct Script.Source writes bypass the Rojo widget"
description: The Assistant's execute_luau can write `Script.Source` directly with PluginSecurity, enabling a fully programmatic sync path that bypasses the Rojo widget entir
tags: [rojo, plugin-security, screenshots]
timestamp: "2026-12-02T15:07:15.972Z"
---

# execute_luau has PluginSecurity: direct Script.Source writes bypass the Rojo widget

The Assistant's execute_luau can write `Script.Source` directly with PluginSecurity, enabling a fully programmatic sync path that bypasses the Rojo widget entirely. Plugin-context HttpService is gated by an Assistant MCP-layer localhost allowlist (not Roblox's), so a HTTP-carrier bulk sync needs that allowlist flag. Also: `PrintWindow` captures Studio's surface even when occluded — use it instead of screen-region captures when the user is actively using the machine.
