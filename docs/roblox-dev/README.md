# Roblox Dev — Professional Practices & Patterns

Extracted from the five reference repos listed in `docs/repos/repos.md`. Each doc states a
practice, shows the evidence it was extracted from (file path + snippet), and explains why it
matters at a professional level.

## Source map

| Repo | What it is | Trust | Main contribution |
| --- | --- | --- | --- |
| [`rojo-rbx/desert-bus-2077`](https://github.com/rojo-rbx/desert-bus-2077) | Official Rojo-ecosystem demo game | ✅ High (Roblox org) | Repo→place mapping, typed networking, CI/CD, server-authoritative sim |
| [`MaximumADHD/Super-Nostalgia-Zone`](https://github.com/MaximumADHD/Super-Nostalgia-Zone) | Shipped open-source game (218 files) | ✅ High (veteran dev, shipped game) | Multi-build publishing, data stores, runtime mesh generation, input gateway |
| [`MiaGobble/Open-Sourced-Projects`](https://github.com/MiaGobble/Open-Sourced-Projects) | 71 archived .rbxl projects in quality tiers | ⚠️ Medium (archival; author says learn from "Modern" tier only) | Worked examples of systems (tycoons, gun systems, Fusion UI) |
| [`KH0DIN/Biggest_Uncopylocked_Roblox_Games_Library`](https://github.com/KH0DIN/Biggest_Uncopylocked_Roblox_Games_Library) | 777 uncopylocked games, 2006–2026 | ⚠️ Medium (preservation archive; pre-2018 games are broken by modern FilteringEnabled) | Classic map/mechanic study corpus |
| [`pogogt12/slime-tycoon-forge`](https://github.com/pogogt12/slime-tycoon-forge) | **Fake repo — no Luau source.** Obfuscated payload loader behind a "Download" button | 🚫 Malware bait | Negative case study → vetting checklist in doc 05 |

## Docs

1. [Project structure & toolchain](01-project-structure-and-toolchain.md) — repo layout, Rojo mapping conventions, property pinning, toolchain pinning
2. [Code architecture](02-code-architecture.md) — sessions, feature scripts, constants, data stores, runtime generation
3. [Networking](03-networking.md) — typed API spec, contract validation, gateways, server authority
4. [Quality, CI & deploy](04-quality-ci-and-deploy.md) — CI pipelines, scripted publishing, dev loop, game-locking
5. [Study corpora & repo vetting](05-study-corpora-and-vetting.md) — using the two .rbxl libraries well, and the slime-tycoon-forge malware case study + vetting checklist

## Fit with this project

Our chosen stack (see `docs/wiki/decisions/` and `docs/research/roblox-agent-stack.md`) is
**Rokit** for toolchain pinning (successor to the Foreman pattern used in these repos),
**Wally** for packages (successor to desert-bus's git submodules), and Rojo 7 for builds.
Where a repo uses an older mechanism, the docs note the modern equivalent.
