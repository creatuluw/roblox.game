---
type: Learning
title: LeonTycoon citizen gait is camera-radius-gated with a 24-rig cap — sample near the camera and report the ratio
description: "Round 12 critic finding: LeonTycoon's citizen limb swing (LifeView.luau) is gated by `ANIMATION.radiusStuds=80` around the CAMERA and capped at `ANIMATION.maxNp"
tags: [leon-tycoon, round-12, gait, lifeview, critic-protocol]
timestamp: "2026-12-04T04:06:18.360Z"
---

# LeonTycoon citizen gait is camera-radius-gated with a 24-rig cap — sample near the camera and report the ratio

Round 12 critic finding: LeonTycoon's citizen limb swing (LifeView.luau) is gated by `ANIMATION.radiusStuds=80` around the CAMERA and capped at `ANIMATION.maxNpcs=24` nearest citizens; all other walkers glide with static limbs (rigs are bare R6 parts, no Motor6D/Animator — swing is client-side CFrame.Angles). At day phase (335 people, 120 cars) there are ~70 peds within 80 studs, so ~70% of visible walkers glide; at closed phase (~35 people) most pose-frame peds swing, which is why rounds 9-11 judged the gait as proven. Gait sampling protocol for critics: place the camera within 80 studs of the sampled peds first, sample MANY movers (>=10), and report the swing RATIO, not just "swing exists at 35 deg". A far-camera sample returns all-zero angles and is not evidence of regression.
