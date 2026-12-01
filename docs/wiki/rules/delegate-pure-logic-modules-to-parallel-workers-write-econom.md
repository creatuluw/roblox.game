---
type: Rule
title: Delegate pure-logic modules to parallel workers, write economy-critical failures inline
description: Parallel workers landed BusinessLogic (24 tests) and SettlementLogic (20 tests) green, but the MarketLogic worker died silently mid-run (files never materialize
tags: [workflow, parallel-workers]
timestamp: "2026-12-01T20:03:22.645Z"
---

# Delegate pure-logic modules to parallel workers, write economy-critical failures inline

Parallel workers landed BusinessLogic (24 tests) and SettlementLogic (20 tests) green, but the MarketLogic worker died silently mid-run (files never materialized). For the highest-stakes module, the assistant rewrote it inline rather than re-rolling — do not retry flaky worker runs for core logic; verify worker output actually materialized and write critical modules by hand.
