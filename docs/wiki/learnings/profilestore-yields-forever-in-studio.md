---
type: Learning
title: ProfileStore yields forever in Studio without API access
description: "When Studio Access to API Services is disabled, `ProfileStore:StartSessionAsync` yields indefinitely inside its no-API path — the `SessionCancel` callback is NO"
tags: [profilestore, studio, datastores, bootstrap]
resource: games/leon-tycoon/src/server/systems/DataSystem.luau
timestamp: "2026-12-01T21:47:28.923Z"
---

# ProfileStore yields forever in Studio without API access

When Studio Access to API Services is disabled, `ProfileStore:StartSessionAsync` yields indefinitely inside its no-API path — the `SessionCancel` callback is NOT honored. Workaround used: race `startSession` against a Studio-only timeout (5s) so an in-memory pseudo-profile fallback engages; live servers are unaffected.

Also without a loaded profile, every QA/setCash call silently reads/writes a throwaway fallback — cash appears stuck. Enable File → Studio Settings → Security → 'Enable Studio Access to API Services' for real persistence in Studio (works since the experience is published).
