---
type: Learning
title: Rojo mapping must include src/shared; worker modules need it mounted
description: Initial Rojo config did not map the game's `src/shared` into the build — worker A flagged it. Always verify Rojo mappings cover all source dirs workers write to
tags: [rojo, config]
resource: games/leon-tycoon/default.project.json
timestamp: "2026-12-01T20:03:22.684Z"
---

# Rojo mapping must include src/shared; worker modules need it mounted

Initial Rojo config did not map the game's `src/shared` into the build — worker A flagged it. Always verify Rojo mappings cover all source dirs workers write to before the first build.
