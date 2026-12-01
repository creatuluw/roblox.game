---
okf_version: "0.2"
---

# Project Knowledge Wiki

<!-- wiki-nav:start -->
## Navigation map

Auto-generated detailed index of every docs/wiki/ concept — the map the LLM uses to locate information. 15 concept(s). Regenerated on init and on wiki_mark_synced. Generated 2026-12-01T17:43:23.355Z.

Each entry: [title](concept-id.md) — description. Links are clickable in /wiki; pass the concept-id (link target minus .md) to wiki_get.

### Core concepts

- [Glossary](glossary.md) — Key terms for this project.
- [Overview](overview.md) — What this project contains and its structure.

### Architecture

- [File tree](architecture/file-tree.md) — Complete project file listing with per-file descriptions.

### Pages

- [docs/roblox-dev/ best-practices doc set](pages/artifacts/docs-roblox-dev-best-practices-doc-set.md) — Six-file doc set (~880 lines) in `E:\roblox.game\docs\roblox-dev\` extracting professional Roblox practices with per-practice source citations: README (index + 
- [Roblox Agent Stack Research Report](pages/artifacts/roblox-agent-stack-research-report.md) — Deep-research deliverable defining the recommended CLIs, MCP servers, and skills for building Roblox games with GLM-5.3-Flash-class models in the pi harness on
- [Roblox Dev Best-Practices Doc Set](pages/artifacts/roblox-dev-best-practices-doc-set.md) — Artifact: extracted best-practices documentation for professional-level Roblox game building.
- [Page Templates](pages/TEMPLATES.md) — Reference templates for Concept, Entity, and Artifact pages. Follow these when using wiki_note_page.

### Decisions

- [Multi-game monorepo managed by moonrepo (moon)](decisions/multi-game-monorepo-managed-by-moonrepo-moon.md) — Context
- [Roblox agent stack chosen around roblox-agent-kit on Windows](decisions/roblox-agent-stack-chosen-around-roblox-agent-kit-on-windows.md) — Selected **`roblox-agent-kit` (JashanMaan28)** as the primary pipeline — the only full kit tested on Windows 11 (41 skills, `build-game` pitch→launch with evide

### Learnings

- [GLM-5.3-Flash agent profile and its Roblox tooling implications](learnings/glm-5-3-flash-agent-profile-and-its-roblox-tooling-implicati.md) — Research findings (Dec 2026) on what GLM-5.3-Flash (320B MoE, 18B active, 1M ctx, native vision, ~$0.15-0.20/$0.50 per M tokens, ~45 tok/s) demands from Roblox
- [Monorepo wiring gotchas: Lune require, moon v2 schema, Rokit walk-up, Rojo parent paths](learnings/monorepo-wiring-gotchas-lune-require-moon-v2-schema-rokit-wa.md) — Verified-on-machine findings while wiring the multi-game Roblox monorepo (Windows, moon 2.6.8, Rokit 1.2.0, Lune 0.11.0, Rojo 7.7.1):
- [repos.md is a URL index, not a practices doc](learnings/repos-md-is-a-url-index-not-a-practices-doc.md) — `docs/repos/repos.md` contains only five repo URLs, not extracted practices. Extracting professional Roblox patterns requires cloning and reading the actual sou
- [slime-tycoon-forge repo is malware bait](learnings/slime-tycoon-forge-repo-is-malware-bait.md) — `pogogt12/slime-tycoon-forge` is not a Roblox project: it contains zero Luau source. Its polished README advertises a "Viscosity engine" with a Download button 
- [slime-tycoon-forge repo is malware bait, not a Roblox engine](learnings/slime-tycoon-forge-repo-is-malware-bait-not-a-roblox-engine.md) — While vetting the reference repos in docs/repos/repos.md (cloned 2026-12-01), `pogogt12/slime-tycoon-forge` was confirmed to be fake/malicious, not a Roblox sou
- [Studio's MCP mcp.bat breaks on every Studio update](learnings/studio-s-mcp-mcp-bat-breaks-on-every-studio-update.md) — The official Roblox Studio MCP server's `mcp.bat` launcher breaks every time Studio updates. The fix is a stable wrapper script: register it in pi with `pi mcp
<!-- wiki-nav:end -->

An [OKF](https://github.com/earendil-works/okf) bundle documenting this project.

- [Overview](./overview.md) — What this project contains and its structure
- [File tree](./architecture/file-tree.md) — Complete project file listing
- [Glossary](./glossary.md) — Key terms for this project
- [Pages](./pages/) — Concepts, entities, and artifacts of this project
