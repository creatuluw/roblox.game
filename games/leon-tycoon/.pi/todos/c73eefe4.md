{
  "id": "c73eefe4",
  "title": "Round-10 #4: honest instance bound + reduction pass + capture contract",
  "tags": [
    "leon-tycoon",
    "round-10",
    "perf"
  ],
  "status": "done",
  "created_at": "2026-12-03T21:40:36.260Z"
}

## Done — gate green (688 passed / 26 files)

1. READ: PerfBudget, PerfGuard(+Boot), CameraRig, QACommandSet, QACommands, init.client, all three specs; plus WorldGen label/billboard creation to price the reduction rules.
2. HONEST BOUND: denominator = SERVER BaseParts (City + Horizon), published at boot by QACommands as `workspace:GetAttribute("ServerPartCount")`. `bound = ceil5k(serverParts x 4.24)`; derivation printed in the audit line. Missing attribute => `bound=unknown` + one warning (never the client's streamed count).
3. REDUCTION PASS: `PerfGuard.trim` (rules + cost table in PerfBudget) — duplicate fascia NameTag when it repeats the RoofNameTag (roof layer kept at 150), a sign face buried within 0.6 studs of a wall (only when the other face is open), surplus SurfaceGui on one face (labels re-parented), blank plates (image-only GUIs excluded). Runs after the boot audit + re-runnable via `Perf.trim`.
4. CAPTURE CONTRACT: `Camera.spec` prints live viewport, session canonical viewport, drift with both deltas, and a stable `pose@WxH#hash` stamp; `Camera.session {}` re-baselines after a deliberate window resize; CameraRig exposes `holdState()` (remaining/age).
5. SPECS: perf_budget (+bound arithmetic/lines/unbounded/reduction contract), perf_guard (server-count pass-through, unknown-bound refusal, trim no-op), qa_commands (capture session/stamp/rebaseline, 38-command surface).
6. GATE: green, 688 passed, 0 failed, 26 files (+12 tests vs 676).
