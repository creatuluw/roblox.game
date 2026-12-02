---
type: Learning
title: Distance decay must attenuate reachable demand, not just relative capture weights
description: First MarketLogic draft applied distance decay only as a relative weight among competing shops, so a lone far shop still captured ~960/1000 demand. Correct mode
tags: [leon-tycoon, market-logic, game-design]
resource: games/leon-tycoon/src/shared/MarketLogic.luau
timestamp: "2026-12-01T20:03:22.634Z"
---

# Distance decay must attenuate reachable demand, not just relative capture weights

First MarketLogic draft applied distance decay only as a relative weight among competing shops, so a lone far shop still captured ~960/1000 demand. Correct model: distance attenuates the pool of demand a shop can actually serve (reach-normalized capture), with competition sharing applied separately. Tests caught this — pure-logic specs with hand-computed fixtures are doing their job.
