---
type: Learning
title: "LeonTycoon aerial pose: WorldGen measuring rig vs capture contract are different sources"
description: "Round 12 critic finding (2026-12-04): LeonTycoon has TWO aerial poses that can drift apart. WorldGen's boot line reports its own measuring-rig pose (e.g. "(573,"
tags: [leon-tycoon, round-12, aerial, capture-contract, critic-protocol]
timestamp: "2026-12-04T05:15:10.651Z"
---

# LeonTycoon aerial pose: WorldGen measuring rig vs capture contract are different sources

Round 12 critic finding (2026-12-04): LeonTycoon has TWO aerial poses that can drift apart. WorldGen's boot line reports its own measuring-rig pose (e.g. "(573,190,393)->(420,0,208) plate 69.6%") while the CAPTURE pose actually served by `Camera.spec {pose="aerial"}` comes from the client pose table in `games/leon-tycoon/src/client/init.client.luau` (~line 771). In round-12 the builder updated WorldGen's rig and claimed the capture pose moved, but the init.client table still held the round-11 pose (636,420,508)->(336,0,208) — the claim was falsified because only one of the two moved. Rule for critics: verify the capture pose by reading `Camera.spec`'s printed cframe (or the init.client source), never the WorldGen boot line; and judge plate-fill % from the actual capture, not WorldGen's self-report.

**Round-13 resolution (2026-12-04, source-verified):** the drift was closed — the capture pose was ported to the WorldGen rig: init.client's `aerial` pose table entry now reads `(573, 190, 393) -> (420, 0, 208)`, matching the WorldGen measuring rig's round-13 values (the round-11 pose (636,420,508) is gone). The verification rule stands: read `Camera.spec`'s printed cframe (or the init.client pose table), never the WorldGen boot line.
