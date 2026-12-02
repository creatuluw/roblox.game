---
type: Learning
title: Specs are linted not type-checked; selene fails on module-name type annotations
description: Headless spec files in this repo are only linted (selene + stylua), not type-checked. Type annotations referencing the module under test by name broke selene — 
tags: [luau, selene, testing-conventions]
timestamp: "2026-12-01T20:03:22.657Z"
---

# Specs are linted not type-checked; selene fails on module-name type annotations

Headless spec files in this repo are only linted (selene + stylua), not type-checked. Type annotations referencing the module under test by name broke selene — omit type annotations in spec files.
