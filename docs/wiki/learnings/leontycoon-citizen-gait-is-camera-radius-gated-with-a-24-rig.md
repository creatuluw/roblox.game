---
type: Learning
title: LeonTycoon citizen gait is camera-radius-gated — sample near the camera and report the ratio
description: "Round-12 finding, round-13 update: citizen limb swing is gated by ANIMATION.radiusStuds=80 around the CAMERA and capped at ANIMATION.maxNpcs=48 (raised from 24), recruited by screen coverage"
tags: [leon-tycoon, round-12, round-13, gait, lifeview, critic-protocol]
resource: games/leon-tycoon/src/client/life/LifeView.luau
timestamp: "2026-12-04T05:15:10.651Z"
---

# LeonTycoon citizen gait is camera-radius-gated with a 24-rig cap — sample near the camera and report the ratio

Round 12 critic finding: LeonTycoon's citizen limb swing (LifeView.luau) is gated by `ANIMATION.radiusStuds=80` around the CAMERA and capped at `ANIMATION.maxNpcs=24` nearest citizens; all other walkers glide with static limbs (rigs are bare R6 parts, no Motor6D/Animator — swing is client-side CFrame.Angles). At day phase (335 people, 120 cars) there are ~70 peds within 80 studs, so ~70% of visible walkers glide; at closed phase (~35 people) most pose-frame peds swing, which is why rounds 9-11 judged the gait as proven. Gait sampling protocol for critics: place the camera within 80 studs of the sampled peds first, sample MANY movers (>=10), and report the swing RATIO, not just "swing exists at 35 deg". A far-camera sample returns all-zero angles and is not evidence of regression.

**Round-13 update (2026-12-04, source-verified):** the cap was raised `ANIMATION.maxNpcs` 24 → 48 and recruitment changed from nearest-first to SCREEN COVERAGE — `LifeView.coverageScore` ranks citizens by apparent size × alignment with the camera's forward ray, and the top 48 within `radiusStuds = 80` get the swing (a street view recruits ~30–40; 48 is the crowded-kerb ceiling, not the norm). The sampling protocol is unchanged: place the camera within 80 studs first, sample >=10 movers, report the swing RATIO.
