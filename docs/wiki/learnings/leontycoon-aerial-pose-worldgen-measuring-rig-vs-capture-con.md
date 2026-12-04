---
type: Learning
title: "LeonTycoon aerial pose: WorldGen measuring rig vs capture contract are different sources"
description: "LeonTycoon has TWO aerial poses that can drift apart. WorldGen's boot line reports its own measuring-rig pose while the CAPTURE pose served by Camera.spec {pose="aerial"} comes from the client pose table in init.client.luau. Round-13 closed the drift; round-14 tightened both to (568,180,380) -> (420,0,208) — 70.8% row-extent fill, corners clip."
tags: [leon-tycoon, round-12, aerial, capture-contract, critic-protocol]
resource: games/leon-tycoon/src/shared/WorldGenPlanData.luau
timestamp: "2026-12-04T05:15:10.651Z"
---

# LeonTycoon aerial pose: WorldGen measuring rig vs capture contract are different sources

Round 12 critic finding (2026-12-04): LeonTycoon has TWO aerial poses that can drift apart. WorldGen's boot line reports its own measuring-rig pose (e.g. "(573,190,393)->(420,0,208) plate 69.6%") while the CAPTURE pose actually served by `Camera.spec {pose="aerial"}` comes from the client pose table in `games/leon-tycoon/src/client/init.client.luau` (~line 771). In round-12 the builder updated WorldGen's rig and claimed the capture pose moved, but the init.client table still held the round-11 pose (636,420,508)->(336,0,208) — the claim was falsified because only one of the two moved. Rule for critics: verify the capture pose by reading `Camera.spec`'s printed cframe (or the init.client source), never the WorldGen boot line; and judge plate-fill % from the actual capture, not WorldGen's self-report.

**Round-13 resolution (2026-12-04, source-verified):** the drift was closed — the capture pose was ported to the WorldGen rig: init.client's `aerial` pose table entry now reads `(573, 190, 393) -> (420, 0, 208)`, matching the WorldGen measuring rig's round-13 values (the round-11 pose (636,420,508) is gone). The verification rule stands: read `Camera.spec`'s printed cframe (or the init.client pose table), never the WorldGen boot line.

**Round-14 update (2026-12-04, source-verified):** both sides moved together again — the rig tightened to `(568, 180, 380) -> (420, 0, 208)` (`WorldGenPlanData.AERIAL_EYE`/`AERIAL_TARGET`) and init.client's table mirrors it verbatim. What round-14 bought, measured with a ROW-EXTENT fill (per pixel row, the plate's left-to-right span / frame width — the spec re-derives it): island plate fills **70.8%** of the 1690x1080 capture (round-12's ray-cast measure said 69.5%), clearing the >=60% bar; **three of the four island corners project off-frame** (the plate overflows the capture instead of being inscribed — the critic's "diamond ~50% max"); and the city body fill rises only 44.5% -> **48.3%, which is the composition ceiling**: 60% body fill needs an eye around 130 studs, where every 120-150-stud skyline tower projects above the frame — the 60%-body-fill invariant and the 140-stud tallest-landmark invariant are mutually exclusive with one eye, so clearing 60% on the built body needs a skyline redesign, not another camera nudge. The moving rail consist is now IN frame (lands at px ~1,561) via the extended station track run (`RAIL_TRACK_RUN`).
