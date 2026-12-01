---
type: Learning
title: "Roblox API key gotchas: name field and unused-key expiry"
description: "On the Roblox API key form: the *Name* field is required (empty causes 'A unique name is required' on save), and even a 'No Expiration' key auto-expires after 6"
tags: [roblox, gotcha]
timestamp: "2026-12-01T17:59:17.877Z"
---

# Roblox API key gotchas: name field and unused-key expiry

On the Roblox API key form: the *Name* field is required (empty causes 'A unique name is required' on save), and even a 'No Expiration' key auto-expires after 60 days of inactivity — regular CI usage keeps it alive. IP restriction should stay off for GitHub runners since their IPs change.
