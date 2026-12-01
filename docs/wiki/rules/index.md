# Rules

- [Gates must fail loudly on zero tests](./gates-must-fail-loudly-on-zero-tests.md) - A silent 0-tests-passed gate run is worse than a red gate — it proves nothing. Evidence: the spec runner initially reported green with 0 tests because of the `l
- [Separate API keys for test vs publish](./separate-api-keys-for-test-vs-publish.md) - When wiring Roblox Open Cloud for CI/testing, use one key with luau-execution-sessions + assets scopes, and create a **separate** publish-only key (`universe-pl
- [Repo game-build workflow: scaffold → game-spec → build-game](./repo-game-build-workflow-scaffold-game-spec-build-game.md) - When starting a new game in this repo: scaffold via `tools/new-game.ps1 <name>`, then run the `game-spec` skill to convert CONTEXT.md + ADRs into `design/GAME_S
- [Delegate pure-logic modules to parallel workers, write economy-critical failures inline](./delegate-pure-logic-modules-to-parallel-workers-write-econom.md) - Parallel workers landed BusinessLogic (24 tests) and SettlementLogic (20 tests) green, but the MarketLogic worker died silently mid-run (files never materialize
- [Agent must drive a real playtest before claiming done](./agent-must-drive-a-real-playtest-before-claiming-done.md) - For game build turns, a first version is not "done" until the agent has personally started a playtest (Studio MCP `start_play`), verified boot logs, walked gene
