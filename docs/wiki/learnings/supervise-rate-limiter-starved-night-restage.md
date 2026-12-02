---
type: Learning
title: supervise() rate limiter starved night restage
description: The CityLife `supervise()` rate limiter throttled even phase changes, so the night restage never fired. Phase changes now restage instantly (with a console prin
tags: [citylife, phases]
timestamp: "2026-12-02T10:19:28.079Z"
---

# supervise() rate limiter starved night restage

The CityLife `supervise()` rate limiter throttled even phase changes, so the night restage never fired. Phase changes now restage instantly (with a console print) instead of being rate-limited like routine adjustments.
