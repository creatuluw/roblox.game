---
type: Learning
title: "Rojo stale-sync failure mode: plugin reconnect persists stale place"
description: "When Studio is reopened mid-round (here at 11:46) its Rojo plugin can show as connected while the place is actually frozen at an old checkpoint — round-03 commi"
tags: [rojo, sync, critic]
timestamp: "2026-12-02T15:07:15.943Z"
---

# Rojo stale-sync failure mode: plugin reconnect persists stale place

When Studio is reopened mid-round (here at 11:46) its Rojo plugin can show as connected while the place is actually frozen at an old checkpoint — round-03 commits never synced and a critic round judged round-02 code. Verify ground truth by probing the Edit datamodel for known-new instances (Theme/LifeView/MapViewModel) or a version canary line in the boot script before trusting any sync.

**Escalation path:** when this happens and Rojo won't patch, there is a byte-exact repair procedure that bypasses the Rojo widget entirely — hash-diff the place against disk, then push the differing sources via codemode bash → `execute_luau` `Script.Source` writes (56/56 byte-identical achieved 2026-12-03): see [[byte-exact-studio-sync-without-rojo-hash-diff-then-codemode-]]. It builds on [[execute-luau-has-pluginsecurity-direct-script-source-writes-]].
