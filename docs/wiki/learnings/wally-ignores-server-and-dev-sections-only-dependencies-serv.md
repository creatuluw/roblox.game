---
type: Learning
title: "wally ignores [server] and [dev] sections: only dependencies / server-dependencies / dev-dependencies install"
description: Symptom
tags: [wally, tooling, packaging, profilestore]
timestamp: "2026-12-01T20:27:02.169Z"
---

# wally ignores [server] and [dev] sections: only dependencies / server-dependencies / dev-dependencies install

## Symptom

`games/leon-tycoon/wally.toml` declares

```toml
[server]
ProfileStore = "lm-loleris/profilestore@1.0.3"

[dev]
Jest = "roblox/jest@3.20.1"
JestGlobals = "roblox/jest-globals@3.20.1"
```

`wally install` reports success ("Downloaded 18 packages") but **neither ProfileStore nor Jest is installed**:
`Packages/` only gains the `[dependencies]` set, `wally.lock` has no entry for them, and
`Packages/_Index/lm-loleris_profilestore@1.0.3/` never appears. Requires of
`ReplicatedStorage.Packages.ProfileStore` then fail at runtime (WaitForChild hang) and at type-check
("Unknown require").

## Root cause

Wally 0.3.2 accepts exactly three dependency tables: `dependencies`, `server-dependencies`,
`dev-dependencies`. `[server]` / `[dev]` are silently ignored (no error, no warning) — the packages are
simply dropped.

## What the correct keys do

- `[dev-dependencies]` → `Packages/` (dev scope, still installed).
- `[server-dependencies]` → **`ServerPackages/`**, a separate folder — NOT `Packages/`.

Verified with a scratch project: `[server-dependencies] ProfileStore = "lm-loleris/profilestore@1.0.3"`
produced `ServerPackages/ProfileStore.lua` + `ServerPackages/_Index/lm-loleris_profilestore@1.0.3/profilestore/ProfileStore.luau`.

Also: a package published with realm `server` (ProfileStore is) is rejected from `[dependencies]` in a shared
manifest — `wally install` fails with "No packages were found that matched (Shared) ... Are you sure this is
a Shared dependency?". So it can only be a `[server-dependencies]` entry.

## Consequences for this repo

Fixing `wally.toml` alone is not enough: `ServerPackages/` must be mapped in `default.project.json` (e.g.
`ServerStorage: { "Packages": { "$path": "ServerPackages" } }`) and required from `ServerStorage.Packages`.
Until then, a server-only package cannot live under `ReplicatedStorage.Packages`.

`DataSystem` copes with either wiring: it looks for `ProfileStore` under `ServerStorage.Packages` **and**
`ReplicatedStorage.Packages`, and if neither exists it warns loudly and runs in-memory (nothing saved) so
Studio playtests are not blocked by the packaging bug.

## Rule

After editing `wally.toml`, prove the install actually happened: grep `wally.lock` for the package name and
check `Packages/_Index/<owner>_<name>@<version>` exists. "Downloaded N packages" is not evidence.
