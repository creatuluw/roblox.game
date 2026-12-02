---
type: Learning
title: Stray Windows-reserved nul file blocks git
description: A builder can emit a file literally named `nul`, a Windows reserved name that git cannot stage/commit normally, blocking commits. Remove it before committing wh
tags: [ops, windows]
timestamp: "2026-12-02T10:19:28.096Z"
---

# Stray Windows-reserved nul file blocks git

A builder can emit a file literally named `nul`, a Windows reserved name that git cannot stage/commit normally, blocking commits. Remove it before committing when a git operation mysteriously fails.
