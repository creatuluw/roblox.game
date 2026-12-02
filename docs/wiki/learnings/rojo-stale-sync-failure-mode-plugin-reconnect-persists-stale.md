---
type: Learning
title: "Rojo stale-sync failure mode: plugin reconnect persists stale place"
description: "When Studio is reopened mid-round (here at 11:46) its Rojo plugin can show as connected while the place is actually frozen at an old checkpoint — round-03 commi"
tags: [rojo, sync, critic]
timestamp: "2026-12-02T15:07:15.943Z"
---

# Rojo stale-sync failure mode: plugin reconnect persists stale place

When Studio is reopened mid-round (here at 11:46) its Rojo plugin can show as connected while the place is actually frozen at an old checkpoint — round-03 commits never synced and a critic round judged round-02 code. Verify ground truth by probing the Edit datamodel for known-new instances (Theme/LifeView/MapViewModel) or a version canary line in the boot script before trusting any sync.
