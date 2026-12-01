# 05 — Study Corpora & Repo Vetting

Two of the five source repos are not code to copy but *corpora to study*. And one of the
five turned out to be malware bait — a lesson worth documenting.

---

## A. The two .rbxl archives

### Biggest Uncopylocked Roblox Games Library (KH0DIN) — 777 games, 2006–2026

**What it is**: preservation archive organized by year then owner
(`2007/Miked - Minigame World.rbxl`, `2007/MrDoomBringer - The Pit.rbxlx`, …). The README
states two facts every user must know:

> *"Most of the games prior to mid 2018 … are broken"* — pre-FilteringEnabled games do not
> work under modern networking.

> *"if you want to publish them, it's always good practice to make sure you understand what
> the code does"* — the maintainer themselves warns these are raw, unaudited files.

**Professional use**:

- **Design archaeology**: study how classic maps (Crossroads, Chaos Canyon, Rocket Arena)
  achieved playability with primitives — sight lines, spawn placement, verticality.
- **Mechanic references**: find the original implementations of mechanics you're building
  (classic swords, tycoons, obbies) and compare against modern approaches.
- **Xml `.rbxlx` files are greppable**: instance classes and script sources can be read
  without Studio (e.g. `grep -o 'class="[A-Za-z]*"' file.rbxlx`).
- Treat everything as **untrusted**: open in a disposable place, never publish directly.

### Open-Sourced-Projects (MiaGobble) — 71 projects in quality tiers

**What it is**: one developer's archive, explicitly tiered in the README:

> - *Legacy* — "mostly here for archival purposes. I don't recommend you learn from these"
> - *Classic* — "not super great in terms of production quality, but they are more usable"
> - *Modern* — "much more recent and are best to learn from. I recommend you use these"

Contents include worked examples of specific systems (tycoons, gun systems, Fusion UI,
donation boards, plugin source, AeroGameFramework-era projects).

**Professional use**: a *queryable set of system implementations* — when you need to see 3
different people's gun systems or tycoon kits, open the Modern tier in Studio and read the
scripts. The tiering itself is a practice: even an archive communicates "learn from this,
not that."

**Shared limitation of both archives**: `.rbxl` is binary — no diffs, no git history, no
code review. They are read-only references, never starting points for a real project. Any
code you take forward belongs in a Rojo text repo (doc 01).

---

## B. Case study: slime-tycoon-forge is fake

**What the repo advertises**: a README for "Viscosity — a Distributed Idle Progression
Engine for Roblox": server-authoritative simulation, session-locked persistence, idempotent
transaction ledger, balance simulator & CI harness… with a big "Download" button SVG linking
to its GitHub Pages site.

**What the repo actually contains** (6 files, zero Luau):

1. `index.html` — an **obfuscated payload loader**: ~10 hidden `<input>` fields holding a
   base64 blob, decoded and XOR'd at runtime with a hard-coded key, then script tags
   extracted from the result and injected into the page.
2. `.github/workflows/xpPrCmcNDfjdow.yml` — a workflow with a randomized name whose only
   job is `setTimeout` + word-list noise ("poke record").
3. `.github/jXZMpBZMlnTjCXl` — a run counter (`run=… ; n=…`), tracking how many victims
   hit it.
4. Two generated SVG "buttons" (preview + Download).

**Verdict**: distribution infrastructure for malicious content, dressed as an open-source
Roblox framework. The polished README was likely AI-generated to rank in searches for
"roblox tycoon source code."

### How to vet any "open-source Roblox game" repo before touching it

- [ ] **Source exists**: advertised features have real `.lua`/`.rbxm` files — count them
      before reading anything. A framework with no Luau is done: leave.
- [ ] **Download buttons point at the repo**: any "Download" going to an external page,
      GitHub Pages app, or a `.zip` release from a 1-day-old account is the classic
      game-source malware pattern.
- [ ] **Workflows are legible**: real CI has meaningful job names and steps. Random-string
      file/workflow names + sleeps + noise = infrastructure, not CI.
- [ ] **No unexplained obfuscation**: base64/XOR blobs in HTML or scripts whose only stated
      purpose is cosmetic ("performance tweak", "build step") — walk away.
- [ ] **History is human**: commit history with varied messages and dates vs. bulk-dumped
      commits; AI-flavored marketing prose ("living substrate", "terminal grimoire") with
      no code behind it is a strong tell.
- [ ] **Telemetry files**: counters, ping records, or "run logs" in the repo mean someone
      is measuring visitors. Ask what for.
- [ ] **License + trust anchors**: org backing (rojo-rbx, Roblox), long-lived author with
      other real repos, explicit license (see doc 04 §7).

**Rule of thumb adopted for this project**: repos from `docs/repos/repos.md` get a trust
rating in `docs/roblox-dev/README.md` before their content informs any practice, and
nothing from an unvetted repo is ever opened, run, or published.
