{
  "id": "fd4ef11b",
  "title": "R12#3: night aerial sky-gradient de-banding via NightSkyGrade",
  "tags": [
    "leon-tycoon",
    "round-12",
    "lighting"
  ],
  "status": "done",
  "created_at": "2026-12-04T02:14:37.441Z"
}

DONE — gate green, 729 passed / 0 failed, 30 files.

- NEW src/shared/NightSkyGrade.luau (pure, engine-free): DAY {0.35, 0.25, 2.2, 3000} == the §7/CORE-07 baseline exactly, NIGHT {0.30, 0.12, 1.7, 5400}, `at(darkness)` lerp + `isNightGrade` + `ditherRatio`.
- LightingSystem.luau: applies the grade every tick (Density/Glare/Haze on CityHaze, integer-guarded StarCount on CitySky), one-per-dusk evidence print, boot guard re-affirming the round-10 night floor 48,60,82 / 54,68,92 (warns on drift), new `skyGrade()` accessor, rig() gained atmosphereGlare/atmosphereHaze/skyGrade/starDitherRatio/nightFloor*.
- NEW tests/night_sky_grade.spec.luau: 6 tests (day endpoint exact, night endpoint, per-cause direction + no-overshoot floors, ramp monotone/clamped/no-step, isNightGrade, floor re-affirm).
Ownership respected: WorldGenPlan/WorldGenPlanData/world_gen_plan.spec untouched (parallel aerial builder's files).
