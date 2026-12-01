---
type: Rule
title: Gates must fail loudly on zero tests
description: "A silent 0-tests-passed gate run is worse than a red gate — it proves nothing. Evidence: the spec runner initially reported green with 0 tests because of the `l"
tags: [testing, ci]
timestamp: "2026-12-01T17:43:40.495Z"
---

# Gates must fail loudly on zero tests

A silent 0-tests-passed gate run is worse than a red gate — it proves nothing. Evidence: the spec runner initially reported green with 0 tests because of the `luau.load` wrapper bug. Always assert testCount > 0 in test runners.
