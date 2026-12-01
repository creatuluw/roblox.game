# ADR-014 — Graphics: modern stylized-realistic (Future lighting, PBR, period architecture kit)

The city's visual bar is **modern stylized-realistic**: Roblox Future lighting, PBR materials, a period-flavored architecture kit, a strong day/night cycle driven by the same real-time server clock as settlement, per-instance building variation, and detail concentrated near player plots with LOD/imposters at distance. Fortnite-quality reference bar. Cosmetics (ADR-013) are reskins of the archetype kit; the bounded cosmetic crowd and car pools (ADR-009) are PBR-dressed.

**Context:** open question 15 was the visual bar and style for the city, and how the visual layer constrains the cosmetics-only monetization surface (ADR-013). Options on the table were (a) MT-era period 3D, (b) modern stylized-realistic, (c) LeonTycoon golden-hour flat-shaded. The user chose (b).

**Consequences:**

- **Lighting.Technology = Future** with PBR materials (MaterialService / PBR-flagged materials) as the baseline render look.
- **The day/night cycle is the settlement clock.** Sky, sun, and local lighting are driven by the same real-time 1:1 server clock that settles the ledger (ADR-001/ADR-002/ADR-005); business hours are visual, not just numeric — the city visibly opens and closes.
- **Determinism-safe variation.** Per-instance building variation is seeded and cosmetic-only, so it never touches the ledger and remains replayable under ADR-002's deterministic command-log.
- **LOD strategy near plots.** Detail concentrates near player plots; distant buildings use LODs/imposters, keeping the 100-player shared city (ADR-003) and the bounded instanced crowd/cars (ADR-009) within render budget.
- **Cosmetics are reskins of the archetype kit** (ADR-013), so the entire paid surface stays a pure skin of the deterministic kit and cannot reach the economy.
- The crowd and car pools remain the ADR-009 bounded instanced pools, now PBR-dressed — the MT "voyeur" feel is kept without expanding the sim.
