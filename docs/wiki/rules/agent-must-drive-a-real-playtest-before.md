---
type: Rule
title: Agent must drive a real playtest before claiming done
description: For game build turns, a first version is not "done" until the agent has personally started a playtest (Studio MCP `start_play`), verified boot logs, walked gene
tags: [testing, workflow, acceptance-criteria]
timestamp: "2026-12-01T21:13:35.016Z"
---

# Agent must drive a real playtest before claiming done

For game build turns, a first version is not "done" until the agent has personally started a playtest (Studio MCP `start_play`), verified boot logs, walked generated content, and checked acceptance criteria. User explicitly requires this gate — never report completion from tests alone.
