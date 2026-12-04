{
  "id": "1c6dabc5",
  "title": "Round-12 aerial composition: full-bleed pose + altitude landmarks + void hue break",
  "tags": [
    "leon-tycoon",
    "round-12",
    "aerial"
  ],
  "status": "completed",
  "created_at": "2026-12-04T01:30:18.327Z",
  "assigned_to_session": "01a23e9e-7b4f-7133-aeea-1cb7bda13683"
}

Files: src/shared/WorldGenPlanData.luau, src/shared/WorldGenPlan.luau, src/server/systems/WorldGen.luau, tests/world_gen_plan.spec.luau

DONE:
1. [x] New canonical pose (573, 190, 393) -> (420, 0, 208): island fill 54.4% -> 69.5%, city 34.1% -> 44.5%, no sky, top edge 3.4 deg under horizon (far ring in shot).
2. [x] Five landmarks re-solved: 120-150 studs, on stone plinths in the bay (visible far shore is the ridge ring -> 4 of 5 old positions were buried/occluded), 186-291 px, crowns in frame at both poses.
3. [x] Void hue break: bay band 120 -> 160, far field repainted bright green (108,120,92) -> cold estuary (84,96,88) + patches; all shafts light stone; ladder asserted numerically (plate 233 warm / field 91 / ridge 60 / bay 52).
4. [x] Cloud-shadow track re-solved (px 196/491/834/1172/1472, in frame at both poses).
5. [x] Ridge re-solved: arc 135..314, radius 460..600 (22 wholly in frame, 33 centres, 94 px shortest).
6. [x] Specs: pose/fill/ridge/surround rewritten to the new numbers + 2 new round-12 tests (hue ladder, full-bleed/horizon) + skyline occlusion-free assertion.
7. [x] WorldGen boot line prints pose + measured fills + landmark heights.
8. [x] GATE GREEN: 723 passed / 0 failed.

Pose to wire into Camera.spec: eye Vector3.new(573, 190, 393) -> look Vector3.new(420, 0, 208).
