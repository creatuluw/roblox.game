# ADR-004 — Slab acquisition: hybrid (list-price purchase + premium auctions)

Regular slabs are bought outright at list price; premium/contested slabs are sold via public timed auctions; and landlord rent is collected from every business on owned blocks (the Monopoly-Tycoon landlord layer is retained).

**Context:** in a persistent shared city (ADR-003), slab ownership must be acquired in a way that is fair, fast, and resistant to griefing. The choice was between public auctions for all slabs (MT-faithful, but slow and friction-heavy for new players) and outright list-price purchase (fast, but removes rivalry). The user chose a hybrid: instant list-price purchase for regular slabs, public timed auctions reserved for premium/contested slabs, and landlord rent on every owned block.

**Consequences:**

- List prices must be prestige-tiered by block (MT 1–5 star blocks); premium slabs are priced/sold via auction rather than flat list price.
- Auctions still require ADR-003's serialized single-authority path (DataStore UpdateAsync / MemoryStore queue) — no private trades, one writer per slab.
- Force-to-auction mechanics on owned slabs (flagging an opponent's block) need cooldowns and rate limits to prevent griefing/harassment in a shared city.
- Landlord rent flows from every business on an owned block; the owner is exempt on their own businesses (MT rule).
