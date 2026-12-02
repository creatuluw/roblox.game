---
type: Learning
title: Lune require + luau.load gotchas
description: In Lune, `require` is compiler-injected and cannot be passed into a `luau.load` chunk's environment (empty env by default). `process.cwd` is a string property, 
tags: [lune, luau, testing]
resource: tools/test.luau
timestamp: "2026-12-01T17:43:40.493Z"
---

# Lune require + luau.load gotchas

In Lune, `require` is compiler-injected and cannot be passed into a `luau.load` chunk's environment (empty env by default). `process.cwd` is a string property, not a function. Dynamic require resolves relative to the runner file, not CWD. `luau.load` on a module returns a wrapper — calling it evaluates the module and returns its value; you must call `chunk()` then invoke the result. Pre-resolving modules into a map injected into the chunk avoids require entirely.
