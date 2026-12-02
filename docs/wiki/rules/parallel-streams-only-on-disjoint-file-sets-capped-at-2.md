---
type: Rule
title: Parallel streams only on disjoint file sets, capped at 2
description: "M2 builders and round-4 visual fixes can fire simultaneously post-verdict because their file sets are disjoint; parallelism is capped at 2 streams. Evidence: M2"
tags: [parallelism, wave-m2]
timestamp: "2026-12-02T10:33:46.447Z"
---

# Parallel streams only on disjoint file sets, capped at 2

M2 builders and round-4 visual fixes can fire simultaneously post-verdict because their file sets are disjoint; parallelism is capped at 2 streams. Evidence: M2 battle plan staged so it launches in parallel with round-4 fixes.
